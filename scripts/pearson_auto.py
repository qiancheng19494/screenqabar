#!/usr/bin/env python3
"""Pearson MyLab 自动答题（Safari + 本机 q.wuyolo.com 额度）。
用法：python3 scripts/pearson_auto.py [--max N]
每轮只读 DOM 文本（不截图），调用一次小模型，执行点选/填答/Check。
"""
import json, os, re, subprocess, sys, time, urllib.request

SERVER = "https://q.wuyolo.com/v1/chat/completions"
TOKEN_FILE = os.path.expanduser("~/Library/Application Support/ScreenQABar/user-token")
EMPTY_LABELS = ("enter your response here", "answer box", "enter your answer")


def token():
    with open(TOKEN_FILE) as f:
        return f.read().strip()


def esc(js):
    return js.replace("\\", "\\\\").replace('"', '\\"')


def run_js(js):
    script = f'''tell application "Safari"
  set target to missing value
  repeat with w in windows
    try
      if (URL of current tab of w) contains "PlayerHomework" then set target to w
    end try
  end repeat
  if target is missing value then return "NO_TARGET"
  set index of target to 1
  activate
  delay 0.05
  return do JavaScript "{esc(js)}" in current tab of window 1
end tell'''
    p = subprocess.run(["osascript", "-e", script], capture_output=True, text=True, timeout=40)
    out = (p.stdout or "").strip()
    if not out:
        raise RuntimeError("EMPTY_JS " + (p.stderr or "")[:200])
    return out


STATE_JS = r'''(function(){
 var f=document.querySelectorAll('iframe');
 if(!f.length) return JSON.stringify({err:'no_iframe'});
 var i=f[0].contentWindow.document.querySelectorAll('iframe');
 if(!i.length) return JSON.stringify({err:'no_inner'});
 var d=i[0].contentWindow.document;
 var t=d.body.innerText.replace(/\s+/g,' ');
 var rs=Array.from(d.querySelectorAll('input[type=radio]')).filter(function(r){return r.offsetParent;}).map(function(r){return r.getAttribute('aria-label')||'';});
 var eqs=Array.from(d.querySelectorAll('.equation.inputField')).filter(function(e){return e.offsetParent;});
 var labs=eqs.map(function(e){var fn=e.querySelector('input.focusNode');return fn?(fn.getAttribute('aria-label')||''):'';});
 var emptyIdx=[];labs.forEach(function(l,idx){for(var k=0;k<3;k++){if(l===['enter your response here','answer box','enter your answer'][k]) emptyIdx.push(idx);}});
 var parts=t.match(/Part \d+ of \d+/g)||[];
 var last=parts[parts.length-1]||'';
 var tc=t.indexOf('Question content area top');
 var hs=t.indexOf('Help me solve');
 var content=tc>=0?t.slice(tc, hs>0?hs:undefined):t;
 var seg=content;
 var pidx=content.lastIndexOf('Part ');
 if(pidx>0) seg=content.slice(pidx);
 if(last && !seg.match(/Part \d+ of \d+/)) seg=last+' '+seg;
 if(seg.length>1800) seg=seg.slice(0,1800);
 var q=(t.match(/Question \d+[^,]*/)||[''])[0];
 return JSON.stringify({q:q,part:last,seg:seg,radios:rs,inputs:eqs.length,emptyIdx:emptyIdx,labs:labs,
   btns:Array.from(d.querySelectorAll('button')).filter(function(b){return b.offsetParent;}).map(function(b){return b.innerText.trim()+'/'+b.disabled;}).slice(-4)});
})()'''

CLICK_JS = r'''(function(){
 var f=document.querySelectorAll('iframe'),i=f[0].contentWindow.document.querySelectorAll('iframe');
 var d=i[0].contentWindow.document;var r=null;
 Array.from(d.querySelectorAll('input[type=radio]')).forEach(function(x){
   var l=(x.getAttribute('aria-label')||'').trim();
   if(l[0]==='%s'&&(l[1]==='.'||l[1]===' ')) r=x;});
 if(!r) return 'NOSEL';
 var rc=r.getBoundingClientRect(),x=rc.left+rc.width/2,y=rc.top+rc.height/2,w=d.defaultView;
 while(w!==w.top){var fe=w.frameElement,fr=fe.getBoundingClientRect();x+=fr.left;y+=fr.top;w=w.parent;}
 var cw=w.outerHeight-w.innerHeight;
 return JSON.stringify({x:Math.round(w.screenX+x),y:Math.round(w.screenY+cw+y)});
})()'''

FOCUS_AT_JS = r'''(function(){
 var f=document.querySelectorAll('iframe'),i=f[0].contentWindow.document.querySelectorAll('iframe');
 var d=i[0].contentWindow.document;
 var eqs=Array.from(d.querySelectorAll('.equation.inputField')).filter(function(e){return e.offsetParent;});
 var e=eqs[%d]; if(!e) return 'NOINPUT';
 var fn=e.querySelector('input.focusNode'); if(!fn) return 'NONODE';
 fn.focus(); return 'ok';
})()'''

SUBMIT_JS = r'''(function(){
 var f=document.querySelectorAll('iframe'),i=f[0].contentWindow.document.querySelectorAll('iframe');
 var d=i[0].contentWindow.document;
 var b=Array.from(d.querySelectorAll('button')).filter(function(x){
   var t=x.innerText.trim();return (t==='Check answer'||t==='Final check')&&x.offsetParent;})[0];
 if(!b||b.disabled) return 'NOBTN';
 b.click(); return 'ok';
})()'''

DIALOG_JS = r'''(function(){
 var f=document.querySelectorAll('iframe'),i=f[0].contentWindow.document.querySelectorAll('iframe');
 var d=i[0].contentWindow.document;
 var ds=Array.from(d.querySelectorAll('.dijitDialog')).filter(function(x){return x.offsetWidth>0});
 return ds.map(function(x){return x.innerText.replace(/\s+/g,' ')}).join(' || ')||'NONE';
})()'''

CLICK_TEXT_JS = r'''(function(){
 var f=document.querySelectorAll('iframe'),i=f[0].contentWindow.document.querySelectorAll('iframe');
 var d=i[0].contentWindow.document;
 var t='%s';
 var bs=Array.from(d.querySelectorAll('.dijitDialog button')).concat(Array.from(d.querySelectorAll('button')));
 var b=bs.filter(function(x){return x.innerText.trim()===t&&x.offsetParent})[0];
 if(!b) return 'NO';
 b.click(); return 'ok';
})()'''


def click_at(x, y):
    subprocess.run(["osascript", "-e",
        f'tell application "System Events" to click at {{{int(x)}, {int(y)}}}'],
        capture_output=True, timeout=20)


def type_text(s):
    if os.path.exists("/tmp/abc"):
        subprocess.run(["/tmp/abc"], capture_output=True)
    subprocess.run(["osascript", "-e",
        'tell application "System Events" to keystroke "{}"'.format(esc(s))],
        capture_output=True, timeout=20)


def type_value(v):
    m = re.match(r"(.*?)(\d+)/(\d+)(.*)$", v)
    if m and "/" in v:
        pre, num, den, post = m.groups()
        type_text(pre + num)
        type_text("/")
        time.sleep(0.05)
        type_text(den)
        time.sleep(0.05)
        subprocess.run(["osascript", "-e", 'tell application "System Events" to key code 124'], capture_output=True)
        time.sleep(0.05)
        if post:
            type_text(post)
    else:
        type_text(v)


def ask(stem, seg, options, nboxes, feedback=""):
    prompt = (
        "题干：\n" + stem + "\n\n当前小问：\n" + seg + "\n\n选项：\n" + "\n".join(options) +
        f"\n\n需要填写的答案框数量：{nboxes}\n"
        + (("上一轮反馈：" + feedback + "\n") if feedback else "")
        + "请只输出 JSON：{\"choice\": \"B\" 或 null, \"fills\": [\"...\"]}。"
        "choice 是选项字母；fills 按答案框从左到右顺序，每个空一个值；没有选项填空数组。"
    )
    body = {
        "model": "deepseek-chat",
        "temperature": 0,
        "max_tokens": 350,
        "messages": [
            {"role": "system", "content": "你解答 Pearson MyLab 数学题，只输出 JSON，不要解释。"},
            {"role": "user", "content": prompt},
        ],
    }
    req = urllib.request.Request(SERVER, data=json.dumps(body).encode(),
                                 headers={"Authorization": "Bearer " + token(),
                                          "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        data = json.loads(r.read())
    text = data["choices"][0]["message"]["content"].strip()
    text = re.sub(r"^```.*?\n|```$", "", text, flags=re.S).strip()
    return json.loads(text)


def fill_form(state, ans, feedback):
    """点选项 + 填写空框；返回提交结果。"""
    choice = (ans.get("choice") or "").strip().upper()
    if choice:
        r = run_js(CLICK_JS % choice)
        if r != "NOSEL":
            c = json.loads(r)
            click_at(c["x"], c["y"])
            time.sleep(0.4)
    fills = [str(x) for x in (ans.get("fills") or []) if str(x).strip()]
    if fills:
        idxs = state.get("emptyIdx") or []
        if not idxs:
            idxs = list(range(state["inputs"]))
        # 只往空框里填，从左到右
        for slot, v in zip(idxs, fills):
            f = run_js(FOCUS_AT_JS % slot)
            if f == "ok":
                type_value(v)
                time.sleep(0.2)
    return run_js(SUBMIT_JS)


def do_part(state, feedback=""):
    seg = state["seg"]
    opts = state["radios"]
    nboxes = len(state.get("emptyIdx") or [])
    stem = state["q"] + " " + seg[:200]
    ans = ask(stem, seg, opts, nboxes, feedback)
    r = fill_form(state, ans, feedback)
    # 还有空框没填：带着反馈再问一次，只补空
    raw2 = run_js(STATE_JS)
    st2 = json.loads(raw2) if raw2.startswith("{") else {"emptyIdx": []}
    if r == "NOBTN" and st2.get("emptyIdx"):
        ans2 = ask(stem, st2["seg"], st2["radios"], len(st2["emptyIdx"]),
                   (feedback + " 还有空未填，请补齐。").strip())
        r = fill_form(st2, ans2, feedback)
    return r


def main():
    max_parts = 30
    args = sys.argv[1:]
    for i, a in enumerate(args):
        if a == "--max" and i + 1 < len(args):
            max_parts = int(args[i + 1])
    last = None
    for n in range(max_parts):
        pre = run_js(DIALOG_JS)
        if pre and pre != "NONE":
            if "Next question" in pre:
                run_js(CLICK_TEXT_JS % "Next question"); time.sleep(2.5); continue
            if "OK" in pre:
                run_js(CLICK_TEXT_JS % "OK"); time.sleep(2.0); continue
        raw = run_js(STATE_JS)
        if not raw.startswith("{"):
            print("状态读取失败：", raw[:120]); return
        st = json.loads(raw)
        if st.get("err"):
            print("ERR", st["err"]); return
        key = (st["q"], st["part"], st["inputs"], tuple(st.get("emptyIdx") or []))
        print(f"[{n}] {st['q']} {st['part']} inputs={st['inputs']} empty={len(st.get('emptyIdx') or [])} radios={len(st['radios'])}")
        if key == last:
            print("no progress, stop"); return
        last = key
        r = do_part(st)
        time.sleep(2.0)
        dlg = run_js(DIALOG_JS)
        if dlg == "NONE": dlg = ""
        print("  submit:", r, "| dialog:", dlg[:140])
        if "incorrect" in dlg.lower() or "not in the correct format" in dlg.lower():
            print("  retry once with feedback")
            st2 = json.loads(run_js(STATE_JS))
            r = do_part(st2, dlg)
            time.sleep(2.0)
            dlg = run_js(DIALOG_JS)
            if dlg == "NONE": dlg = ""
            print("  retry dialog:", dlg[:140])
        if dlg:
            if "Next question" in dlg:
                run_js(CLICK_TEXT_JS % "Next question"); time.sleep(2.5); continue
            if "OK" in dlg:
                run_js(CLICK_TEXT_JS % "OK"); time.sleep(2.0); continue
        run_js(SUBMIT_JS)
        time.sleep(2.0)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("错误：%s" % exc)
        raise SystemExit(1)

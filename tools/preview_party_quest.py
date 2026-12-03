"""Render an offline layout preview from the addon's actual Lua-created controls."""
from pathlib import Path
import re
import sys
import json
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'addons/tests'))
import run_party_quest_tests as tests
lua = tests.lua
lua.execute('''
    resetPQ()
    DATA[1].name='Wolves Across the Border'; DATA[2].name='A Threat Within'; DATA[3].name='Report to Goldshire'
    PQ.peers[PQ.me]=member({[1]=quest(1,true),[2]=quest(2,false,4)}, {[3]=true})
    PQ.peers['Bob-Realm']=member({[1]=quest(1,false,6),[2]=quest(2,false,1)}, {[3]=true})
    PQ.Replan(); if not PQ.frame then PQ.CreateUI() end
    PQ.frame:Show(); PQ.frame.tab='route'; PQ.RefreshUI()
''')
if '--talents' in sys.argv:
    lua.execute('''
        local p=TalentFixture(); PQ.OpenTalents(); PQ.frame.talentClass='MAGE'; PQ.frame.talentBuild=p.build.id
        PQ.frame.talentOrder=false; PQ.frame.talentLevel=20; PQ.frame.talentControls.level:SetText('20'); PQ.RefreshUI()
    ''')
elif '--dungeons' in sys.argv:
    lua.execute('''
        DungeonFixture(); PQ.OpenDungeons(); PQ.SelectDungeon(900)
        local peer=member({}, {[11]=true,[12]=true}); peer.dungeonChecked={[11]=true,[12]=true}
        PQ.peers['Bob-Realm']=peer; PQ.RefreshUI()
    ''')
elif '--catalog' in sys.argv or '--raids' in sys.argv or '--empty' in sys.argv:
    lua.execute('''
        DungeonFixture(); PQ.OpenDungeons(); PQ.selectedDungeon=nil; PQ.RefreshUI()
    ''')
    report=ROOT/f'outputs/ForeverPartyQuest-{lua.globals().PQ.version}-instance-audit.json'
    if not report.exists():
        reports=sorted((ROOT/'outputs').glob('ForeverPartyQuest-*-instance-audit.json'),key=lambda p:p.stat().st_mtime)
        if reports: report=reports[-1]
    if report.exists():
        data=json.loads(report.read_text())
        catalog=lua.table()
        for d in data['instances']:
            catalog[d['id']]=lua.table_from(dict(id=d['id'],name=d['name'],kind=d['kind'],quests=lua.table_from({i:True for i in d['quests']})))
        lua.globals().PQ.dungeons=catalog
        lua.execute("PQ.dungeonIndexReady=true; PQ.dungeonIssues={}; PQ.frame.catalogOffsets={}; PQ.frame.showUnavailable=true")
        lua.execute("PQ.OpenDungeons('raids')" if '--raids' in sys.argv else "PQ.OpenDungeons()")
        if '--empty' in sys.argv:
            lua.execute('PQ.SelectDungeon(3790)')
panel = lua.globals().PQ.frame
left, bottom, width, height = panel.GetRect(panel)
scale = 2
image = Image.new('RGB', (int(width + 40) * scale, int(height + 64) * scale), '#111923')
draw = ImageDraw.Draw(image)
draw.rectangle((20*scale, 20*scale, (width+20)*scale, (height+20)*scale), fill='#0c0e11', outline='#4d4533', width=2)
fonts = {n: ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf', n * scale) for n in (10,11,12,16)}
def clean(s):
    return re.sub(r'\|c[0-9A-Fa-f]{8}|\|r', '', str(s or '')).replace('||','|')
def text(x,y,s,n=12,color='#d8e4eb',max_width=None):
    value=clean(s)
    if max_width:
        while value and draw.textlength(value,font=fonts[n])>max_width*scale:
            value=value[:-2]+'…'
    draw.text((x*scale,y*scale),value,font=fonts[n],fill=color)
for _, control in lua.globals().FRAMES.items():
    if not control.IsVisible(control): continue
    parent=control['parent']; belongs=False
    while parent:
        if parent['name']=='ForeverPartyQuestFrame': belongs=True; break
        parent=parent['parent']
    if not belongs: continue
    rect=control.GetRect(control)
    if not rect or rect[0] is None: continue
    x,y,w,h=rect; x=x-left+20; y=height-(y-bottom)-h+20
    kind=control['kind']
    if kind=='Button' and control['caption']:
        selected=control['selected']
        draw.rectangle((x*scale,y*scale,(x+w)*scale,(y+h)*scale),fill='#30291a' if selected else '#121417',outline='#e0ba70' if selected else '#404040')
    elif kind=='Button' and control['title'] and control['state']:
        draw.rectangle((x*scale,y*scale,(x+w)*scale,(y+h)*scale),fill='#171a1d')
    elif kind=='Button' and control['text']:
        draw.rounded_rectangle((x*scale,y*scale,(x+w)*scale,(y+h)*scale),radius=3*scale,fill='#183039',outline='#3c6268')
        text(x+8,y+3,control['text'],11,'#d1e8df',w-12)
    elif kind=='EditBox':
        draw.rectangle((x*scale,y*scale,(x+w)*scale,(y+h)*scale),outline='#5a9292',fill='#183039')
        text(x+6,y+3,control['text'],11)
    elif kind=='CheckButton':
        draw.rectangle(((x+4)*scale,(y+4)*scale,(x+21)*scale,(y+21)*scale),outline='#5a9292',fill='#183039')
        if control['checked']:
            draw.line(((x+7)*scale,(y+12)*scale,(x+11)*scale,(y+17)*scale,(x+18)*scale,(y+7)*scale),fill='#65d9bc',width=2*scale)
    elif kind=='FontString':
        n=16 if control['font']=='GameFontNormalLarge' else 11 if control['font']=='GameFontHighlightSmall' else 12
        raw=control['text']
        color='#e0ba70' if '|cffe0ba70' in raw or (control['parent'] and control['parent']['selected']) else '#65d9bc' if '|cff65d9bc' in raw else '#ffd46d' if '|cffffd46d' in raw else '#78baff' if '|cff78baff' in raw else '#d8e4eb'
        if control['wordWrap'] and h>=28:
            lines=[]; current=''
            for word in clean(raw).split():
                candidate=(current+' '+word).strip()
                if current and draw.textlength(candidate,font=fonts[n])>w*scale:
                    lines.append(current); current=word
                else: current=candidate
            if current: lines.append(current)
            for index,line in enumerate(lines[:2]): text(x,y+index*15,line,n,color,w)
        else: text(x,y,raw,n,color,w)
text(20,height+34,'OFFLINE LAYOUT PREVIEW • Sample party • Actual Lua controls; fonts and native art approximated',10,'#879ca8')
suffix='talents' if '--talents' in sys.argv else 'dungeons' if '--dungeons' in sys.argv else 'raids' if '--raids' in sys.argv else 'empty' if '--empty' in sys.argv else 'catalog' if '--catalog' in sys.argv else 'preview'
out=ROOT/f'outputs/ForeverPartyQuest-{lua.globals().PQ.version}-{suffix}.png'
image.save(out)
print(out)

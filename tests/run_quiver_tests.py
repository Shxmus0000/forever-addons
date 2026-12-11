"""Load the shipped hunter addon and exercise bag, equipment and login events."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime


def client(player_class):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((root / "tests/wow_mock.lua").read_text("utf-8"))
    lua.globals().playerClass = player_class
    lua.execute("""
        UnitClass=function() return playerClass,playerClass end
        schedule={}; C_Timer.After=function(_,call) table.insert(schedule,call) end
        function drain()
            local n=0
            while #schedule>0 do n=n+1; assert(n<=3); table.remove(schedule,1)() end
        end
        secret={}; issecretvalue=function(v) return rawequal(v,secret) end
        equipment={[18]=100,[20]=200,[21]=201}
        slots={[0]=3,2,2,0,0}; bags={[0]={}, {}, {}}
        types={[100]={2,2},[101]={2,18},[102]={2,3},[103]={2,16},
            [200]={11,2},[201]={1,0},[202]={11,3},[300]={6,2},[301]={6,3},[302]={6,2}}
        GetInventoryItemID=function(unit,slot) assert(unit=='player'); return equipment[slot] end
        C_Item.GetItemInfoInstant=function(id)
            local t=types[id]; if t then return id,nil,nil,nil,nil,t[1],t[2] end
        end
        C_Container={
            ContainerIDToInventoryID=function(b) return 19+b end,
            GetContainerNumSlots=function(b) assert(b>=0 and b<=4); return slots[b] end,
            GetContainerItemInfo=function(b,s) return bags[b][s] end,
            HasContainerItem=function(b,s) return unreadableBag==b and s==1 end,
        }
        CursorHasItem=function() return moving end
        alerts={}; chat={}; SOUNDKIT={RAID_WARNING=8959}
        PlaySound=function(kit)
            assert(kit==SOUNDKIT.RAID_WARNING)
            local banner=ForeverQuiverWarning
            assert(banner:IsVisible())
            local message=banner.title:GetText()..' '..banner.detail:GetText()
            assert(TextOnly(chat[#chat])==message)
            table.insert(alerts,message)
        end
        print=function(s) table.insert(chat,s) end
        function put(b,s,id,n) bags[b][s]={itemID=id,stackCount=n} end
        function fire(e,...)
            for _,f in ipairs(FRAMES) do
                if f:IsEventRegistered(e) then f:GetScript('OnEvent')(f,e,...) end
            end
        end
        function update() fire('BAG_UPDATE_DELAYED'); drain() end
    """)
    folder = root / "ForeverQuiver"
    ns = lua.table()
    for file in (folder / "ForeverQuiver.toc").read_text().splitlines():
        if file.endswith(".lua"):
            lua.execute((folder / file).read_text("utf-8"), folder.name, ns, name=file)
    return lua


hunter = client("HUNTER")
hunter.execute("""
    ForeverQuiverDB={low=-3}; fire('PLAYER_LOGIN'); assert(ForeverQuiverDB.low==100)
    put(1,1,300,455); put(1,2,302,50); put(0,1,300,520); put(2,1,301,300)
    fire('PLAYER_ENTERING_WORLD'); drain(); assert(#alerts==0)
    put(1,1,300,50); fire('UNIT_INVENTORY_CHANGED','player'); fire('BAG_UPDATE_DELAYED')
    assert(#schedule==1); drain()
    assert(#alerts==1 and alerts[1]:find('100 arrows in your quiver!') and alerts[1]:find('520 in other bags'))
    put(1,1,300,1); update(); assert(#alerts==1)
    bags[1]={}; update(); assert(#alerts==2 and alerts[2]:find('Quiver empty!'))
    put(0,1,300,100); update(); assert(#alerts==3 and alerts[3]:find('100 arrows left!'))
    bags[0]={}; update(); update(); assert(#alerts==4 and alerts[4]:find('Out of arrows!'))
    put(1,1,300,150); update(); assert(not ForeverQuiverWarning:IsVisible())
    put(1,1,300,15); update(); assert(#alerts==5)
    SlashCmdList.FOREVERQUIVER('10'); drain(); assert(#alerts==5)
    equipment[18]=101; put(1,1,300,10); update(); assert(#alerts==6)
    SlashCmdList.FOREVERQUIVER('bad'); assert(chat[#chat]:find('10 arrows') and ForeverQuiverDB.low==10)
    equipment[18]=102; fire('PLAYER_EQUIPMENT_CHANGED'); drain(); assert(#alerts==6)
    put(2,1,301,5); update(); assert(#alerts==7 and alerts[7]:find('5 bullets left!'))
    equipment[20]=202; bags[1]={}; update(); assert(#alerts==8 and alerts[8]:find('Ammo pouch empty!'))
    equipment[18]=103; update(); equipment[18]=nil; update(); assert(#alerts==8)
    equipment[18]=100; equipment[20]=200; equipment[21]=nil; slots[2]=0; put(1,1,300,505)
    update(); bags[1]={}; unreadableBag=1; update(); assert(#alerts==8)
    unreadableBag=nil; bags[1][1]={itemID=300,stackCount=secret}; update(); assert(#alerts==8)
    bags[1][1]={itemID=999,stackCount=3}; update(); assert(#alerts==8)
    bags[1]={}; moving=true; update(); assert(#alerts==8)
    moving=false; slots[1]=0; update(); assert(#alerts==8)
    slots[1]=2; update(); assert(#alerts==9 and alerts[9]:find('Out of arrows!'))
    SlashCmdList.FOREVERQUIVER('10001'); assert(ForeverQuiverDB.low==10)
""")
milestones = client("HUNTER")
milestones.execute("""
    ForeverQuiverDB={low=350}; fire('PLAYER_LOGIN')
    put(1,1,300,501); put(0,1,302,100); update(); assert(#alerts==0)
    put(1,1,300,500); update(); assert(#alerts==1 and alerts[1]:find('500 arrows in your quiver!'))
    put(1,1,300,400); update(); assert(#alerts==2 and alerts[2]:find('500 arrows left!'))
    CLOCK=CLOCK+5; ForeverQuiverWarning:GetScript('OnUpdate')(ForeverQuiverWarning)
    assert(ForeverQuiverWarning:IsVisible())
    put(1,1,300,350); update(); assert(#alerts==3 and alerts[3]:find('350 arrows in your quiver!'))
    CLOCK=CLOCK+1; ForeverQuiverWarning:GetScript('OnUpdate')(ForeverQuiverWarning)
    assert(ForeverQuiverWarning:IsVisible())
    CLOCK=CLOCK+5; ForeverQuiverWarning:GetScript('OnUpdate')(ForeverQuiverWarning)
    assert(not ForeverQuiverWarning:IsVisible())
    put(1,1,300,249); update(); assert(#alerts==4 and alerts[4]:find('349 arrows left!'))
    put(1,1,300,200); update(); assert(#alerts==5 and alerts[5]:find('200 arrows in your quiver!'))
    bags[0]={}; update(); update(); assert(#alerts==6 and alerts[6]:find('200 arrows left!'))
    put(1,1,300,201); update(); put(1,1,300,200); update(); assert(#alerts==7)
    put(1,1,300,501); update(); assert(#alerts==7 and not ForeverQuiverWarning:IsVisible())
    SlashCmdList.FOREVERQUIVER('500'); drain()
    put(1,1,300,500); update(); update(); assert(#alerts==8 and alerts[8]:find('500 arrows left!'))
    put(1,1,300,501); update(); put(1,1,300,175); update(); update()
    assert(#alerts==9 and alerts[9]:find('175 arrows left!'))
    SlashCmdList.FOREVERQUIVER(''); assert(chat[#chat]:find('500 and 200') and ForeverQuiverDB.low==500)
""")
loose = client("HUNTER")
loose.execute("""
    equipment[20]=nil; slots[1]=0; put(0,1,300,200)
    fire('PLAYER_LOGIN'); fire('PLAYER_ENTERING_WORLD'); drain()
    assert(#alerts==1 and alerts[1]:find('200 arrows left!'))
    update(); assert(#alerts==1)
    put(0,1,300,505); update()
    put(0,1,300,500); update(); assert(#alerts==2 and alerts[2]:find('500 arrows left!'))
    put(0,1,300,201); update(); put(0,1,300,200); update(); assert(#alerts==3)
""")
other = client("MAGE")
other.execute("fire('PLAYER_LOGIN'); update(); assert(#alerts==0 and not ForeverQuiverDB and not SlashCmdList.FOREVERQUIVER)")
print("Passed quiver, pouch, reserves, 500/200 arrow reminders, custom thresholds, banner, sound, restocking, weapon swaps, partial data and non-hunter checks.")

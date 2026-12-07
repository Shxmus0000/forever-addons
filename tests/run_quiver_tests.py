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
        alerts={}; chat={}
        UIErrorsFrame={AddMessage=function(_,s) table.insert(alerts,s) end}
        print=function(s) table.insert(chat,s) end
        function put(b,s,id,n) bags[b][s]={itemID=id,stackCount=n} end
        function fire(e,...)
            local f=FRAMES[#FRAMES]; if f:IsEventRegistered(e) then f:GetScript('OnEvent')(f,e,...) end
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
    put(1,1,300,55); put(1,2,302,50); put(0,1,300,220); put(2,1,301,300)
    fire('PLAYER_ENTERING_WORLD'); drain(); assert(#alerts==0)
    put(1,1,300,50); fire('UNIT_INVENTORY_CHANGED','player'); fire('BAG_UPDATE_DELAYED')
    assert(#schedule==1); drain()
    assert(#alerts==1 and alerts[1]:find('Quiver low! 100 arrows') and alerts[1]:find('220 in other bags'))
    put(1,1,300,1); update(); assert(#alerts==1)
    bags[1]={}; update(); assert(#alerts==2 and alerts[2]:find('Quiver empty!'))
    put(0,1,300,100); update(); assert(#alerts==3 and alerts[3]:find('Ammo low!'))
    bags[0]={}; update(); update(); assert(#alerts==4 and alerts[4]=='Out of arrows!')
    put(1,1,300,150); update(); put(1,1,300,15); update(); assert(#alerts==5)
    SlashCmdList.FOREVERQUIVER('10'); drain(); assert(#alerts==5)
    equipment[18]=101; put(1,1,300,10); update(); assert(#alerts==6)
    SlashCmdList.FOREVERQUIVER('bad'); assert(chat[#chat]:find('10 arrows') and ForeverQuiverDB.low==10)
    equipment[18]=102; fire('PLAYER_EQUIPMENT_CHANGED'); drain(); assert(#alerts==6)
    put(2,1,301,5); update(); assert(#alerts==7 and alerts[7]:find('5 bullets carried'))
    equipment[20]=202; bags[1]={}; update(); assert(#alerts==8 and alerts[8]:find('Ammo pouch empty!'))
    equipment[18]=103; update(); equipment[18]=nil; update(); assert(#alerts==8)
    equipment[18]=100; equipment[20]=200; equipment[21]=nil; slots[2]=0; put(1,1,300,105)
    update(); bags[1]={}; unreadableBag=1; update(); assert(#alerts==8)
    unreadableBag=nil; bags[1][1]={itemID=300,stackCount=secret}; update(); assert(#alerts==8)
    bags[1][1]={itemID=999,stackCount=3}; update(); assert(#alerts==8)
    bags[1]={}; moving=true; update(); assert(#alerts==8)
    moving=false; slots[1]=0; update(); assert(#alerts==8)
    slots[1]=2; update(); assert(#alerts==9 and alerts[9]=='Out of arrows!')
    SlashCmdList.FOREVERQUIVER('10001'); assert(ForeverQuiverDB.low==10)
""")
other = client("MAGE")
other.execute("fire('PLAYER_LOGIN'); update(); assert(#alerts==0 and not ForeverQuiverDB and not SlashCmdList.FOREVERQUIVER)")
print("Passed hunter quiver, pouch, reserves, thresholds, restocking, weapon swaps, partial data and non-hunter checks.")

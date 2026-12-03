"""Geometry preview of actual Lua-created controls, using the offline UI mock.

This is a layout check, not an in-game screenshot. Fonts and native frame art are approximated.
"""
from pathlib import Path
import re
import sys
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "addons/tests"))
if "--manual-actions" in sys.argv or "--enchant-queue" in sys.argv or "--theme" in sys.argv:
    # Focused UI previews load the same native handlers and test fixtures without
    # rerunning the full scanner/performance suite for each layout adjustment.
    runner = ROOT / "addons/tests/run_tests.py"
    source = runner.read_text(encoding="utf-8")
    env = {"__file__": str(runner)}
    exec(compile(source[:source.index('for name in ("profit_tests.lua"')], str(runner), "exec"), env)
    lua = env["lua"]
    lua.execute("events.dispatch(nil,'ADDON_LOADED','ForeverProfit');resetMarket();NewAH();test=function()end")
    for name in ("inventory_ledger_sourcing_tests.lua", "planning_tests.lua", "selling_tests.lua", "shopping_flow_tests.lua",
                 "vendor_deals_tests.lua", "disenchant_deals_tests.lua", "disenchant_buy_tests.lua", "disenchant_queue_tests.lua",
                 "enchant_queue_tests.lua", "recipe_market_tests.lua", "shopping_layout_tests.lua", "selling_side_tests.lua"):
        lua.execute((ROOT / "addons/tests" / name).read_text(encoding="utf-8"))
else:
    import run_tests
    lua = run_tests.lua
SCALE = 2
fonts = {}
def font(size=12):
    if size not in fonts:
        fonts[size] = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", max(1, round(size * SCALE)))
    return fonts[size]

def clean(text):
    return re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", icon_placeholders(text))

def icon_placeholders(text):
    # Actual WoW file IDs resolve in game; previews reserve the icon's space.
    return re.sub(r"\|T.*?\|t", "▣", str(text or ""))

def inline_colors(text, default):
    """Keep WoW's inline profit colours scoped to their actual text spans."""
    text = icon_placeholders(text)
    result, cursor, current = [], 0, default
    for tag in re.finditer(r"\|c([0-9a-fA-F]{8})|\|r", text):
        result.extend([current] * (tag.start() - cursor))
        current = "#" + tag.group(1)[2:] if tag.group(1) else default
        cursor = tag.end()
    result.extend([current] * (len(text) - cursor))
    return result

def wrap(text, width, size):
    result = []
    for line in clean(text).split("\n"):
        words, current = line.split(" "), ""
        for word in words:
            candidate = (current + " " + word).strip()
            if current and font(size).getlength(candidate) > width * SCALE:
                result.append(current); current = word
            else:
                current = candidate
        result.append(current)
    return result

def render(panel, path, tab=None, profession=False):
    ah = lua.globals().AuctionHouseFrame
    progress = ah.ForeverProfitScanProgress if tab and ah else None
    progress = progress if progress and progress.IsVisible(progress) else None
    tab_height = int(ah['fpTabsHeight'] or 32) if tab and ah else 32
    height = 680 if profession else (564 + tab_height - 32 if tab else max(564, int(panel["height"]) + 66))
    width = 1180 if profession else (int(ah['width']) if tab and ah else max(800, int(panel["width"]) + 190))
    im = Image.new("RGB", (width*SCALE, height*SCALE), "#171c21")
    draw = ImageDraw.Draw(im)
    def rect(x,y,w,h,fill,outline=None):
        draw.rectangle((x*SCALE,y*SCALE,(x+w)*SCALE,(y+h)*SCALE), fill=fill, outline=outline, width=1)
    def txt(x,y,text,size=12,fill="#dce1e5"):
        draw.text((x*SCALE,y*SCALE),clean(text),font=font(size),fill=fill)
    title = ((profession if isinstance(profession,str) else "Leatherworking") + " 140 / 225  |  Native profession window preview") if profession else (
        "Auction House  /  Forever Profit" if tab else "Forever Profit  /  Dialog preview")
    txt(14,5,"AH" if progress else title,14,"#dfba70")
    identity = lua.eval("tostring")
    native_browse = tab == "Buy" and ah and identity(panel) == identity(ah.BrowseResultsFrame)
    origin_x, origin_y = (195, 73) if native_browse else ((8, 30) if tab or profession else (95, 30))
    rect(0 if tab else origin_x,29,width-1 if tab else float(panel["width"]),474 if tab else float(panel["height"]),"#171511", "#9e8354")
    if native_browse:
        rect(230,42,241,22,"#131c21","#7e7058"); txt(238,43,ah.SearchBar.SearchBox.GetText(ah.SearchBar.SearchBox),12)
        rect(553,42,93,22,"#322d21","#7e7058"); txt(571,43,"Filter",12,"#dfba70")
        rect(656,42,132,22,"#601b17","#7e7058"); txt(690,43,"Search",12,"#dfba70")
        for i,label in enumerate(("Weapons","Armor","Containers","Consumables","Trade Goods","Ammo","Recipes","Quest Items","Miscellaneous")):
            rect(8,76+i*25,171,23,"#24231f","#61553c"); txt(15,77+i*25,label,12,"#dfba70")
        item_list=panel.ItemList
        columns = [column for _, column in item_list.tableBuilder.GetColumns(item_list.tableBuilder).items()]
        starts, cursor = [], origin_x
        header_y = origin_y + float(panel.ForeverProfitFilter.GetHeight(panel.ForeverProfitFilter)) + 1
        for column in columns:
            starts.append(cursor)
            header = column.GetHeaderFrame(column)
            if header:
                text = header.GetText(header)
                if text == 'DE profit': text += ' ↓' if lua.globals().FP.db.settings.auctionDisenchantSort == 'desc' else ''
                txt(cursor+6,header_y,text,11,'#dfba70')
            cursor += column.GetFullWidth(column)
        for i in range(1,min(10,int(item_list.getNumEntries()))+1):
            row=item_list.getEntry(i); y=header_y+25+(i-1)*30
            rect(origin_x,y,cursor-origin_x,29,"#26241c" if i%2 else "#191a17")
            rect(starts[1]+8,y+3,22,22,"#47553a","#b5aa6e")
            name=lua.globals().FP.ItemName(row.itemKey.itemID)
            while font(12).getlength(name)> (columns[1].GetCellWidth(columns[1])-38)*SCALE: name=name[:-2]+'…'
            txt(starts[1]+36,y+4,name,12,"#8cdaa0")
            txt(starts[0]+12,y+4,lua.globals().FP.Money(row.minPrice),12,"#f0cc80")
            txt(starts[-3]+12,y+4,str(int(row.totalQuantity)),12)
            value=panel.ForeverProfitFilter['values'][row]; profit=value.profit if value else None
            text=lua.globals().FP.ProfitText(profit) if profit is not None else ('Scan' if value and value.missing=='prices' else '--')
            color=('#8cdaa0' if profit>0 else '#f09589' if profit<0 else '#dce1e5') if profit is not None else '#f0bd70'
            txt(cursor-6-font(12).getlength(clean(text))/SCALE,y+4,text,12,color)
    def backdrop_colors(f):
        c, border, backdrop = f['backdropColor'], f['borderColor'], f['backdrop']
        # These are previews of native artwork, not a flat tint of WHITE8X8.
        bg = str(backdrop['bgFile'] or '') if backdrop else ''
        if 'UI-DialogBox-Background' in bg: return '#191816', '#a08c65'
        if 'UI-TextBackground-BackdropBackground' in bg: return '#171611', '#625236'
        return (tuple(int(c[i]*255) for i in (1,2,3)),
                tuple(int(border[i]*255) for i in (1,2,3)) if border else None)
    if panel['backdropColor']:
        fill, border = backdrop_colors(panel)
        rect(origin_x, origin_y, float(panel['width']), float(panel['height']), fill, border)
    positions = {identity(panel): (origin_x, origin_y, float(panel['width']), float(panel['height']))}
    def children(f):
        layers = {'BACKGROUND': 0, 'BORDER': 1, 'ARTWORK': 2, 'OVERLAY': 3, 'HIGHLIGHT': 4}
        return sorted(f['children'].items(), key=lambda pair: (
            layers.get(pair[1]['drawLayer'], 3) if pair[1]['kind'] in ('Texture','FontString') else 5,
            pair[1]['drawSublevel'] or 0, pair[0]))
    def walk(f, px, py, clip_bottom=503, clip_top=29):
        if f["shown"] is False or f["alpha"] == 0:
            return
        x,y=px,py
        point=f["points"][1] if len(f["points"]) else None
        w,h=float(f["width"] or 0),float(f["height"] or 0)
        if point and isinstance(point[2], (int,float)):
            parent=positions.get(identity(f['parent']), (px,py,0,0))
            x,y=parent[:2]
            if "RIGHT" in point[1]: x+=parent[2]-w
            elif point[1] in ("TOP", "CENTER", "BOTTOM"): x+=(parent[2]-w)/2
            if "BOTTOM" in point[1]: y+=parent[3]-h
            elif point[1] in ("LEFT", "CENTER", "RIGHT"): y+=(parent[3]-h)/2
            x+=point[2];y-=point[3]
        elif point and len(point)>=5:
            relative=positions.get(identity(point[2]), (px,py,0,0))
            x,y=relative[:2]
            if "RIGHT" in point[3]: x+=relative[2]
            elif point[3] in ("TOP", "CENTER", "BOTTOM"): x+=relative[2]/2
            if "BOTTOM" in point[3]: y+=relative[3]
            elif point[3] in ("LEFT", "CENTER", "RIGHT"): y+=relative[3]/2
            x+=point[4];y-=point[5]
            if "RIGHT" in point[1]: x-=w
            elif point[1] in ("TOP", "CENTER", "BOTTOM"): x-=w/2
            if "BOTTOM" in point[1]: y-=h
            elif point[1] in ("LEFT", "CENTER", "RIGHT"): y-=h/2
        # Stretch regions between their native opposing anchors.
        if len(f['points']) > 1:
            second=f['points'][2]
            if isinstance(second[2], (int,float)):
                relative=positions.get(identity(f['parent']), (px,py,0,0)); target=second[1]; dx,dy=second[2],second[3]
            else:
                relative=positions.get(identity(second[2]), (px,py,0,0)); target=second[3]; dx,dy=second[4],second[5]
            rx=relative[0]+(relative[2] if 'RIGHT' in target else 0)+dx
            ry=relative[1]+(relative[3] if 'BOTTOM' in target else 0)-dy
            if 'RIGHT' in second[1]: w=max(0,rx-x)
            if 'BOTTOM' in second[1]: h=max(0,ry-y)
        positions[identity(f)]=(x,y,w,h)
        if y>=clip_bottom: return
        def region_rect(rx, ry, rw, rh, fill, outline=None):
            top, bottom = max(ry, clip_top), min(ry + rh, clip_bottom)
            if bottom > top:
                rect(rx, top, rw, bottom - top, fill, outline)
        kind=f["kind"]
        if f["backdropColor"] and w>0 and h>0:
            fill, border = backdrop_colors(f)
            region_rect(x,y,w,h,fill,border)
            if f['fpWoWWindow']: region_rect(x+4,y+4,w-8,h-8,fill,'#514735')
        if kind=="Line" and f["startPoint"] and f["endPoint"]:
            start,end=f["startPoint"],f["endPoint"]
            c=f["color"];color=tuple(int(c[i]*255) for i in (1,2,3)) if c else '#dfba70'
            draw.line(((x+start[3])*SCALE,(y-start[4])*SCALE,(x+end[3])*SCALE,(y-end[4])*SCALE),
                      fill=color,width=max(1,int((f['thickness'] or 1)*SCALE)))
        if kind=="Texture" and f["color"]:
            parent=f["parent"];c=f["color"]
            alpha=c[4] if len(c)>=4 else 1
            color=tuple(int(c[i]*255*alpha+[11,14,17][i-1]*(1-alpha)) for i in (1,2,3))
            # The solid safety backing sits below the native backdrop center.
            # An opaque WHITE8X8 center was already drawn with the frame above.
            backdrop=parent['backdrop']; tint=parent['backdropColor']
            behind_center=(identity(f)==identity(parent['fpOpaqueBackground']) and backdrop and tint and
                           'WHITE8X8' in str(backdrop['bgFile']) and tint[4]==1)
            if not behind_center:
                region_rect(x,y,float(parent['width']) if f['allPoints'] else w,float(parent['height']) if f['allPoints'] else h,color)
        elif kind=="Texture" and (f["texture"] or f["atlas"]):
            # Icon geometry only; native WoW file IDs supply the real artwork in game.
            iw, ih = (positions.get(identity(f['parent']), (x,y,w,h))[2:] if f['allPoints'] else (w,h))
            if iw>0 and ih>0:
                if str(f['texture'] or '').endswith('ForeverProfit\\Media\\Logo') and y>=clip_top and y+ih<=clip_bottom:
                    logo=Image.open(ROOT/'addons/ForeverProfit/Media/Logo.tga').convert('RGB').resize((round(iw*SCALE),round(ih*SCALE)),Image.Resampling.LANCZOS)
                    im.paste(logo,(round(x*SCALE),round(y*SCALE)))
                else:
                    region_rect(x,y,iw,ih,"#4f5b36","#b4a366")
                    if iw>=24 and y+4>=clip_top and y+16<=clip_bottom: txt(x+5,y+4,"*",12,"#ebce8d")
        if kind in ("Button","EditBox"):
            if kind=="EditBox": region_rect(x,y,w,h,"#141b21","#4a5259")
            elif f["caption"]: region_rect(x,y,w,h,"#60251e" if f["selected"] else "#3d1714", "#c1a15f" if f["selected"] else "#70604a")
            elif f["text"]: region_rect(x,y,w,h,"#631714" if f["enabled"] else "#272623","#9e8354" if f['fpGuided'] else "#61553c")
            if f["text"] and not f['caption'] and y+3>=clip_top and y+15<=clip_bottom:
                text=clean(f["text"]); offset=max(3,(w*SCALE-font().getlength(text))/2/SCALE)
                txt(x+offset,y+3,text,12,"#e1c389" if f["enabled"] else "#697079")
        elif kind=="CheckButton":
            region_rect(x+3,y+4,17,17,"#10161a","#625b43")
            if f["checked"] and y+4>=clip_top and y+21<=clip_bottom:
                draw.line([((x+6)*SCALE,(y+12)*SCALE),((x+10)*SCALE,(y+17)*SCALE),
                           ((x+18)*SCALE,(y+6)*SCALE)],fill="#dfba70",width=2*SCALE)
        elif kind=="FontString":
            size=16 if f["font"]=="GameFontNormalLarge" else 12
            color="#dce1e5"
            c=f["color"]
            if c: color=tuple(int(c[i]*255) for i in (1,2,3))
            plain=clean(f['text']); colors=inline_colors(f['text'],color); cursor=0
            lines=wrap(f["text"],w or 400,size)
            if f["wordWrap"] is False:
                lines=[]
                for value in clean(f['text']).split('\n'):
                    if font(size).getlength(value)>w*SCALE:
                        while value and font(size).getlength(value+'…')>w*SCALE: value=value[:-1]
                        value+='…'
                    lines.append(value)
            for n,line in enumerate(lines):
                top=y+n*(size+3)
                if top+size>clip_bottom: break
                start=plain.find(line.rstrip('…'),cursor)
                if start<0: start=cursor
                cursor=start+len(line)
                if top < clip_top: continue
                extra = max(0,w-font(size).getlength(line)/SCALE)
                offset = extra if f['justifyH']=='RIGHT' else extra/2 if f['justifyH']=='CENTER' else 0
                run,run_color='',None
                for index,char in enumerate(line):
                    char_color=colors[start+index] if start+index<len(colors) else color
                    if run and char_color!=run_color:
                        txt(x+offset,top,run,size,run_color);offset+=font(size).getlength(run)/SCALE;run=''
                    run+=char;run_color=char_color
                if run: txt(x+offset,top,run,size,run_color)
        if kind=="ScrollFrame":
            clip_bottom=min(clip_bottom,y+h);clip_top=max(clip_top,y)
        for _,child in children(f):
            offset = float(f["verticalScroll"] or 0) if kind=="ScrollFrame" and identity(child)==identity(f["scrollChild"]) else 0
            walk(child,x,y-offset,clip_bottom,clip_top)
    # Panel itself has an AH-relative anchor. Child positions come from the real Lua UI.
    for _,child in children(panel):
        if not progress or identity(child) != identity(progress):
            walk(child,origin_x,origin_y,503 if tab else height-30)
    if progress:
        positions[identity(ah)] = (0, 0, float(ah['width']), float(ah['height']))
        walk(progress, 0, 0, 503, 0)
    if tab and ah:
        for index, native_tab in ah.Tabs.items():
            point = native_tab['points'][1]
            if not point: continue
            tab_scale = float(native_tab.GetScale(native_tab))
            pos = float(point[4]) * tab_scale
            top = 517 - (float(point[5]) + float(native_tab['height'])) * tab_scale
            name = str(native_tab.GetText(native_tab))
            if name == 'ItemSell': name = 'Sell'
            selected = index == ah['selectedTab']
            tab_width = float(native_tab['width']) * tab_scale
            # Include the native XML's outer texture extents, not just its button width.
            anchors = lua.globals().NATIVE_TAB_ANCHORS
            left = min(anchors.Left.x, anchors.LeftActive.x) * tab_scale
            right = max(anchors.Right.x, anchors.RightActive.x) * tab_scale
            rect(pos+left,top,tab_width+right-left,32*tab_scale,"#3b3425" if selected else "#24231f","#a48a55" if selected else "#61553c")
            offset = max(3*tab_scale, (tab_width-font(12*tab_scale).getlength(name)/SCALE)/2)
            txt(pos+offset,top+3*tab_scale,name,12*tab_scale,"#e0ba70" if selected else "#b7bec6")
    txt(12,height-18,"OFFLINE LAYOUT PREVIEW — illustrative prices; actual Lua controls; fonts/art approximated",10,"#8a939a")
    im.save(path)

out = ROOT / "outputs"
out.mkdir(exist_ok=True)
version = lua.globals().FP.version
if "--theme" in sys.argv:
    lua.execute("""
        PlanningFixture();NewAH();FP.ahAttached=nil;FP.ahOpen=true
        local names={'Barbaric Harness','Fine Leather Tunic','Guardian Belt','Dark Leather Boots',"Hillman's Shoulders",'Handstitched Leather Cloak'}
        local template=FP.db.recipes[1001];local recipes={}
        for i,name in ipairs(names) do
            local r=FP.Copy(template);r.id=1000+i;r.name=name;r.outputID=200+i;r.outputKey=key(r.outputID)
            r.professionName='Leatherworking';r.professionID=165;recipes[r.id]=r
            FACTS[r.outputID]={name=name,sell=120+i*25,class=4,level=20};save(r.outputID,400+i*120,50,20)
        end
        TestRecipes(recipes);FP.selectedID=1001;FP.search=nil;FP.onlyProfitable=false;FP.professionFilter=nil
        FP.ShowWindow('recipes');FP.Refresh()
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-theme-ah-recipes.png", "Recipes")
    lua.execute("FP.ahOpen=false;AuctionHouseFrame:Hide();FP.Navigate('recipes',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-theme-main.png")
    lua.execute("FP.ShowPlanner('budget')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-theme-planning.png")
    lua.execute("FP.ShowSettings()")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-theme-settings.png")
    lua.execute("FP.ShowProfessions()")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-theme-professions.png")
    lua.execute("FP.ShowTools('profit')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-theme-history.png")
    lua.execute("ShoppingLayoutFixture();Click(AuctionHouseFrame.ForeverProfitShopping.rows[1])")
    render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-theme-shopping.png", "Shopping List")
    lua.execute("SellingSideFixture();FP.Navigate('selling','inventory');Click(AuctionHouseFrame.ForeverProfitSelling.rows[1])")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-theme-selling.png", "Selling tools")
    lua.execute("AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSellSide, out / f"ForeverProfit-{version}-theme-sell-side.png")
    lua.execute("""
        FACTS[80001]={name='Fine Leather Tunic',sell=224,class=4,level=17,gear=true}
        FACTS[80002]={name='Green Silk Pack',sell=750,class=1,level=0,gear=true}
        VendorDealsFixture({{id=80001,buyout=100},{id=80002,buyout=700}}).full();FP.Navigate('deals','vendor')
        Click(AuctionHouseFrame.ForeverProfitDeals.vendor.rows[1])
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-theme-vendor.png", "Vendor")
    lua.execute("DisenchantDealsFixture().finish();FACTS[90001].name='Scouting Gloves';FP.Navigate('deals','disenchant');Click(AuctionHouseFrame.ForeverProfitDeals.disenchant.rows[1])")
    render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-theme-disenchant.png", "Disenchanting")
    lua.execute("RecipeMarketFixture();SaveRecipeOffer(1000);FP.ShowRecipeMarket(165);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1])")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-theme-buy-recipes.png", "Buy recipes")
    lua.execute("PREVIEW_ENCHANT=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;PREVIEW_ENCHANT.open(10);PREVIEW_ENCHANT.select('bag-bracers')")
    render(lua.globals().FP.enchantQueueFrame, out / f"ForeverProfit-{version}-theme-enchant.png")
    lua.execute("FP.CloseEnchantQueue();FP.nativeProfessionPage=nil;FP.AttachProfessionUI();FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-theme-profession.png", profession="Enchanting")
    lua.execute("PREVIEW_BUY=DealBuyFixture();PREVIEW_BUY.start(3)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-theme-buy.png")
    print("Rendered the branded workspace, AH pages, profession panels and action helpers.")
    raise SystemExit
if "--enchant-queue" in sys.argv:
    lua.execute("""
        PREVIEW_ENCHANT=EnchantQueueFixture()
        FP.db.settings.oneClickEnchants=true;PREVIEW_ENCHANT.confirmation=true
        for i=2,6 do PREVIEW_ENCHANT.item('bracers-'..i,90001,0,i) end
        PREVIEW_ENCHANT.open(10);PREVIEW_ENCHANT.select('bag-bracers')
    """)
    render(lua.globals().FP.enchantQueueFrame, out / f"ForeverProfit-{version}-enchant-queue.png")
    lua.execute("PREVIEW_ENCHANT.click()")
    render(lua.globals().FP.enchantQueueFrame, out / f"ForeverProfit-{version}-enchant-casting.png")
    lua.execute("PREVIEW_ENCHANT.finish();FP.CloseEnchantQueue();FP.nativeProfessionPage=nil;FP.AttachProfessionUI();FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-enchant-profession.png", profession="Enchanting")
    print("Rendered the enchanting quantity helper, casting state and profession shortcut.")
    raise SystemExit
if "--manual-actions" in sys.argv:
    lua.execute("""
        PREVIEW_DE=DisenchantQueueFixture()
        FACTS[90001].name='Barbaric Harness';FACTS[90002].name='Fine Leather Tunic'
        for i=3,8 do PREVIEW_DE.item(i,90001,'extra-'..i) end
        PREVIEW_DE.event('BAG_UPDATE_DELAYED');PREVIEW_DE.select('tunic');PREVIEW_DE.select('boots')
        FP.disenchantQueueFrame.autoLoot:SetChecked(true);Click(FP.disenchantQueueFrame.autoLoot)
    """)
    render(lua.globals().FP.disenchantQueueFrame, out / f"ForeverProfit-{version}-disenchant-queue.png")
    lua.execute("PREVIEW_DE.click()")
    render(lua.globals().FP.disenchantQueueFrame, out / f"ForeverProfit-{version}-disenchant-casting.png")
    lua.execute("FP.CloseDisenchantQueue();PREVIEW_BUY=DealBuyFixture();FP.db.settings.chainBuyConfirmations=true;PREVIEW_BUY.start(3)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-confirmations.png")
    print("Rendered the manual disenchant queue, casting state and purchase confirmation setting.")
    raise SystemExit
if "--recipe-wishlist" in sys.argv:
    lua.execute("RecipeDisenchantFixture();NewAH();FP.ahAttached=nil;FP.ShowWindow('recipes')")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-recipe-disenchant.png", "Recipes")
    lua.execute("FP.ShowSelling(1)")
    render(lua.globals().FP.sellingFrame, out / f"ForeverProfit-{version}-recipe-disenchant-details.png")
    lua.execute("FP.sellingFrame:Hide();WishlistFixture();FP.SaveWishlistItem(key(100,20),3);FP.SaveWishlistItem(key(101),8)")
    lua.execute("FACTS[102]={name='Green Silk Pack',class=1,level=20};FP.SaveWishlistItem(key(102,20),2)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-wishlist.png")
    lua.execute("FP.frame:Hide();AuctionHouseFrame:SelectBrowseResult({itemKey=key(100,20),minPrice=400})")
    lua.execute("AuctionHouseFrame.ItemBuyFrame:SetSize(622,440);AuctionHouseFrame.ItemBuyFrame:SetPoint('TOPLEFT',AuctionHouseFrame,'TOPLEFT',170,-64)")
    render(lua.globals().AuctionHouseFrame.ItemBuyFrame, out / f"ForeverProfit-{version}-wishlist-listing-controls.png")
    print("Rendered recipe disenchant profits and wishlist/listing controls.")
    raise SystemExit
if "--selling-update" in sys.argv:
    lua.execute("""
        CancelBatchFixture();FP.ShowCancelAll(nil,true)
    """)
    render(lua.globals().FP.cancelReview, out / f"ForeverProfit-{version}-cancel-active-review.png")
    lua.execute("Click(FP.cancelReview.start);FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-cancel-active-progress.png", "Selling")
    lua.execute("FP.StopCancelBatch();PayoutFixture();EssenceSellingFixture(10938,5,10000,40000);FP.ShowSellingTools('inventory');FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-essence-combine.png", "Selling")
    lua.execute("EssenceSellingFixture(10939,4,20000,40000);FP.ShowSellingTools('inventory');FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-essence-split.png", "Selling")
    print("Rendered all-active cancellation review/progress and both essence selling recommendations.")
    raise SystemExit
if "--auction-search" in sys.argv:
    lua.execute("""
        local rows={AuctionSearchRow(nil,300),AuctionSearchRow(nil,200,20,7),AuctionSearchRow(nil,900)}
        local preview=AuctionSearchFixture(rows)
        for _,name in ipairs({'ItemSellFrame','CommoditiesSellFrame','WoWTokenSellFrame'}) do
            AuctionHouseFrame[name]=AuctionHouseFrame[name] or CreateFrame('Frame',nil,AuctionHouseFrame)
            AuctionHouseFrame[name].GetItem=function() end
        end
        FP.ahAttached=nil;FP.AttachAuctionUI();AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
        FP.SetAuctionDisenchantProfit(false);FP.SetAuctionDisenchantSort('desc');FP.SetAuctionSearchPrices(nil,1000);preview.finish()
        AuctionHouseFrame.SearchBar.SearchBox:SetText('Leather')
        FP.SaveAuctionSearchPreset('Leather bargains')
    """)
    render(lua.globals().AuctionHouseFrame.BrowseResultsFrame, out / f"ForeverProfit-{version}-auction-search.png", "Buy")
    lua.execute("save(10940,nil);CLOCK=CLOCK+2;FP.AuctionSearchTick();FP.AuctionSearchTick()")
    render(lua.globals().AuctionHouseFrame.BrowseResultsFrame, out / f"ForeverProfit-{version}-auction-search-missing.png", "Buy")
    lua.execute("FP.ShowAuctionSearchPresets();Click(AuctionHouseFrame.BrowseResultsFrame.ForeverProfitFilter.presetsFrame.rows[1])")
    render(lua.globals().AuctionHouseFrame.BrowseResultsFrame.ForeverProfitFilter.presetsFrame, out / f"ForeverProfit-{version}-saved-filters.png")
    print("Rendered the native auction profit column, price filters, missing-price state and saved filters.")
    raise SystemExit
if "--focused-tabs" in sys.argv:
    lua.execute("FirstSaleFixture();NewAH();FP.ahAttached=nil;FP.ahOpen=true;FP.ShowWindow('recipes');FP.selectedID=1001;FP.Refresh()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-focused-recipes.png", "Recipes")
    lua.execute("WorkflowFixture();FP.ShowWindow('shopping')")
    render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-focused-shopping.png", "Shopping List")
    lua.execute("Click(AuctionHouseFrame.ForeverProfitShopping.guide)")
    render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-next-step-guide.png")
    lua.execute("PotentialPayoutFixture();FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-focused-selling.png", "Selling tools")
    lua.execute("""
        NewAH();FP.ahAttached=nil
        FACTS[80001]={name='Fine Leather Tunic',sell=224,class=4,level=17,gear=true}
        FACTS[80002]={name='Green Silk Pack',sell=750,class=1,level=0,gear=true}
        VendorDealsFixture({{id=80001,buyout=100},{id=80002,buyout=700}}).full();FP.Navigate('deals','vendor')
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-vendor-tab.png", "Vendor deals")
    lua.execute("""
        DisenchantDealsFixture().finish();FACTS[90001].name='Scouting Gloves';FP.Navigate('deals','disenchant')
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-disenchant-tab.png", "Disenchanting")
    lua.execute("""
        RecipeMarketFixture();SaveRecipeOffer(1000);local db=FP.RecipeMarketDB()
        db.items[900].name='Pattern: Guardian Belt';FACTS[900].name=db.items[900].name
        for i,name in ipairs({"Hillman's Cloak",'Dark Leather Gloves','Heavy Leather Gloves','Fine Leather Tunic','Green Leather Belt'}) do
            local id=900+i;local recipe=FP.Copy(FP.db.catalog[555]);recipe.id=555+i;recipe.name=name;FP.db.catalog[recipe.id]=recipe
            FACTS[id]={name='Pattern: '..name,class=9,subclass=1}
            db.items[id]={itemID=id,name=FACTS[id].name,recipeID=recipe.id,professionID=165};SaveRecipeOffer(2000+i*1000,1,id)
        end
        db.lastBrowse=NOW-60;FP.ShowRecipeMarket(165);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1])
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-buy-recipes-tab.png", "Buy recipes")
    lua.execute("AuctionHouseFrame.ForeverProfitRecipeMarket.panel.scroll:SetVerticalScroll(180)")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-buy-recipes-details.png", "Buy recipes")
    lua.execute("""
        AuctionHouseFrame.Tabs[8]:SetText('Disenchanting opportunities');AuctionHouseFrame.Tabs[9]:SetText('Buy profession recipe books')
        FP.LayoutAuctionTabs(AuctionHouseFrame)
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-compact-tabs.png", "Buy recipes")
    lua.execute("FP.ahOpen=false;AuctionHouseFrame:Hide();FP.Navigate('recipes',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-native-menu.png")
    lua.execute("FP.ShowSettings()")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-native-settings.png")
    lua.execute("FP.ShowPlanner('budget')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-native-planning.png")
    lua.execute("LayoutFixture();FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame.CraftingPage.ForeverProfitDetails, out / f"ForeverProfit-{version}-profession-guide.png")
    print("Rendered focused AH pages, compact tabs, recipe investments, native-themed windows and the Next step guide.")
    sys.exit(0)
if "--styled-tooltips" in sys.argv:
    lua.execute("TooltipEnchantingFixture(15);GameTooltip:SetBagItem(0,1)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-item-tooltip.png")
    lua.execute("SHIFT=true;GameTooltip:SetBagItem(0,1)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-expanded-tooltip.png")
    lua.execute("TooltipEnchantingFixture(45);GameTooltip:SetItemKey(200,25,0)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-unlikely-tooltip.png")
    lua.execute("""
        NewAH();FP.ahAttached=nil;DisenchantDealsFixture().finish()
        C_TooltipInfo={GetHyperlink=function() return {lines={{leftText='Armor'}}} end}
        FP.Navigate('deals','disenchant')
        local button=AuctionHouseFrame.ForeverProfitDeals.disenchant.rows[1]
        button:GetScript('OnEnter')(button)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-deal-tooltip.png")
    lua.execute("""
        FACTS[81001]={name='Light Leather',sell=100,class=7}
        VendorDealsFixture({{id=81001,quantity=100,buyout=9000}}).full();FP.Navigate('deals','vendor')
        local button=AuctionHouseFrame.ForeverProfitDeals.vendor.rows[1];button:GetScript('OnEnter')(button)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-vendor-tooltip.png")
    lua.execute("local side=SellingSideFixture();local button=side.rows[1];button:GetScript('OnEnter')(button)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-selling-tooltip.png")
    lua.execute("FP.ShowHelpTooltip(UIParent,'Quantity to buy','Enter 1-200 items. Whole auctions only; the helper never buys more than requested.')")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-styled-help-tooltip.png")
    print("Rendered styled item, expanded, skill-up, disenchant deal, vendor, selling and help tooltips.")
    sys.exit(0)
if "--disenchant-restrictions" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local s=DisenchantDealsFixture({{id=90001,buyout=250},{id=20406,buyout=1},{id=19972,buyout=1}})
        FACTS[20406]={name='Twilight Cultist Mantle',quality=2,class=4,level=20,equip='INVTYPE_SHOULDER',gear=true,sell=80}
        FACTS[19972]={name='Lucky Fishing Hat',quality=2,class=4,level=20,equip='INVTYPE_HEAD',gear=true,sell=80}
        s.finish();assert(#FP.DisenchantDealRows()==1);FP.Navigate('deals','disenchant')
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-restricted-deals-filtered.png", "Deals")
    lua.execute("""
        DisenchantTooltipFixture()
        FACTS[20406]={name='Twilight Cultist Mantle',quality=2,class=4,level=20,equip='INVTYPE_SHOULDER',sell=80}
        save(20406,100,5,20);GameTooltip:SetItemKey(20406,20,0)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-restricted-armor-tooltip.png")
    lua.execute("GameTooltip:SetItemKey(200,25,0)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-eligible-armor-tooltip.png")
    print("Rendered filtered disenchant deals and restricted/eligible non-wand tooltips.")
    sys.exit(0)
if "--buy-tooltip-fixes" in sys.argv:
    lua.execute("BUY_FIX=AuctionBuyFixture();BUY_FIX.start(3);BUY_FIX.ready=false;FP.DealBuyTick()")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-waiting.png")
    lua.execute("BUY_FIX.ready=true;BUY_FIX.tick(.1)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-ready.png")
    lua.execute("Click(FP.dealBuyFrame.buy);assert(BUY_FIX.popup:IsShown());FP.StopDealBuy()")
    lua.execute("""
        DisenchantTooltipFixture()
        FACTS[11082]={name='Greater Astral Essence',class=7,quality=2,level=25,sell=0}
        TEST_INV[0]={{itemID=11082,stackCount=7,hyperlink='item:11082',itemKey=key(11082,25)}}
        C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemLevel==0} end
        local quote=FP.NewObservation(key(11082));quote.nativeKey,quote.commodity=true,true
        FP.AddListing(quote,2176,100);FP.SaveObservation(FP.FinishObservation(quote))
        GameTooltip:SetBagItem(0,1)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-material-tooltip.png")
    lua.execute("""
        FACTS[11288]={name='Greater Magic Wand',class=2,quality=2,level=23,sell=1,equip='INVTYPE_RANGEDRIGHT'}
        C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false} end
        save(11288,214,5,23);GameTooltip:SetItemKey(11288,23,0)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-crafted-wand-tooltip.png")
    print("Rendered waiting/ready purchase controls, recovered material prices and excluded wand tooltips.")
    sys.exit(0)
if "--undercut-checks" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil;SellingFixture();AuctionHouseFrame:Show();FP.ahOpen=true
        FACTS[11082]={name='Greater Astral Essence',sell=0,class=7,level=25,stackSize=20}
        OWNED={{auctionID=91,itemKey=key(11082,25),buyoutAmount=2177,quantity=7,status=0,timeLeftSeconds=21600},
            {auctionID=92,itemKey=key(101),buyoutAmount=40,quantity=12,status=0,timeLeftSeconds=3600}}
        C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=true,itemName=FP.ItemName(k.itemID)} end
        C_AuctionHouse.GetCancelCost=function() return 0 end
        C_AuctionHouse.CanCancelAuction=function() return true end
        FP.RememberAuctionKey(key(11082),true)
        FP.RecordCompetition(key(11082),true,{{unit=2177,quantity=7,own=true,auctionID=91,competitorQuantity=0},
            {unit=2176,quantity=11,competitorQuantity=11},{unit=2177,quantity=2,competitorQuantity=2}})
        CLOCK=CLOCK+2;NOW=NOW+2
        FP.RecordCompetition(key(11082),true,{{unit=2177,quantity=7,own=true,auctionID=91,competitorQuantity=0},
            {unit=2100,quantity=13,competitorQuantity=13},{unit=2177,quantity=4,competitorQuantity=4}})
        FP.CompetitionCheck(key(101),'failed','The item response was incomplete or timed out. Previous prices kept.')
        FP.ShowSellingTools('listed');FP.listed.awaitOwned=nil;FP.listed.ownedReady=true
        FP.scanner.message='Undercut scan complete: 1 item updated, 1 unavailable. Retry the failed check.'
        AuctionHouseFrame.ForeverProfitSelling.selected=91;FP.Refresh()
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitSelling
    render(host, out / f"ForeverProfit-{version}-undercut-essence.png", "Selling tools")
    lua.execute("AuctionHouseFrame.ForeverProfitSelling.selected=92;FP.RefreshSellingUI()")
    render(host, out / f"ForeverProfit-{version}-undercut-retry.png", "Selling tools")
    print("Rendered resolved commodity undercuts, quantity changes and failed-check details.")
    sys.exit(0)
if "--potential" in sys.argv or "--combined-totals" in sys.argv:
    lua.execute("""
        PotentialPayoutFixture()
        GetMoney=function() return 326712 end
        OWNED[1].buyoutAmount=24000;OWNED[2].buyoutAmount=18000;OWNED[3].buyoutAmount=2400
        local posted=FP.LedgerDB().auctions
        posted[701]={itemID=100,itemKey=key(100,20),quantity=1,buyout=24000,deposit=200,commodity=false}
        posted[702]={itemID=100,itemKey=key(100,20),quantity=1,buyout=18000,deposit=100,commodity=false}
        posted[703].buyout=2400;posted[703].deposit=120
        FACTS[102]={name='Green Silk Pack',sell=750,level=0,class=1,stackSize=1}
        FACTS[103]={name='Fine Leather Tunic',sell=224,level=17,class=4,stackSize=1}
        for i=4,9 do
            local id=i%2==0 and 102 or 103
            OWNED[i]={auctionID=700+i,itemKey=key(id),quantity=1,buyoutAmount=6000+i*100,status=0,timeLeftSeconds=3600}
            posted[700+i]={itemID=id,itemKey=key(id),quantity=1,buyout=OWNED[i].buyoutAmount,deposit=80,commodity=false}
        end
        OWNED[4].buyoutAmount=nil;OWNED[4].bidAmount=4500
        FP.ObserveMailboxGold({mails={{money=12500,cod=0,expires=NOW+86400}},at=NOW,
            complete=true,totalKnown=true,invoicesReady=true})
        events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');FP.RefreshSellingUI()
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitSelling
    render(host, out / f"ForeverProfit-{version}-potential-listed.png", "Selling tools")
    lua.execute("FP.ShowSellingTools('inventory')")
    render(host, out / f"ForeverProfit-{version}-potential-bags.png", "Selling tools")
    lua.execute("AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Auctions);FP.RefreshSellingUI()")
    side = lua.globals().AuctionHouseFrame.ForeverProfitSellSide
    render(side, out / f"ForeverProfit-{version}-potential-side.png")
    lua.execute("AuctionHouseFrame.ForeverProfitSellSide.fpLayoutPanel.resize(356)")
    render(side, out / f"ForeverProfit-{version}-potential-side-compact.png")
    lua.execute("FP.ahOpen=false;AuctionHouseFrame:Hide();FP.ShowSellingTools('listed')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-potential-standalone.png")
    print("Rendered component balances, combined proceeds and totals including carried gold across selling views.")
    sys.exit(0)
if "--live-buy" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local s=ConcurrentDealBuyFixture('disenchant',true)
        FACTS[90001].name='Scouting Gloves'
        s.begin();FP.Navigate('deals','disenchant');FP.RefreshVendorDealsUI();FP.RefreshAuctionScanProgress()
        LIVE_BUY_PREVIEW=s
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-buy-live-deals.png", "Deals")
    lua.execute("LIVE_BUY_PREVIEW.startLive(2);FP.RefreshAuctionScanProgress();FP.RefreshDealBuyUI()")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-during-scan.png")
    render(host, out / f"ForeverProfit-{version}-scan-while-buying.png", "Deals")
    lua.execute("LIVE_BUY_PREVIEW.buy();LIVE_BUY_PREVIEW.ack(101);LIVE_BUY_PREVIEW.tick();FP.RefreshDealBuyUI()")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-next-during-scan.png")
    lua.execute("""
        LIVE_BUY_PREVIEW.cleanup();NewAH();FP.ahAttached=nil
        local s=ConcurrentDealBuyFixture('vendor');FP.Navigate('deals','vendor')
        FP.RecheckVendorDeals();s.startLive();FP.RefreshAuctionScanProgress();FP.RefreshVendorDealsUI();FP.RefreshDealBuyUI()
    """)
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-buy-during-recheck.png")
    print("Rendered live Buy action, concurrent price check, continued scan progress and next purchase.")
    sys.exit(0)
if "--live-deals" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local s=LiveDealsFixture({{id=80001,quantity=4,buyout=120},{id=90001,quantity=3,buyout=600}})
        FACTS[80001]={name='Light Leather',class=7,sell=50}
        FACTS[90001].name='Scouting Gloves'
        s.begin();s.step();FP.Navigate('deals','vendor');FP.RefreshAuctionScanProgress();FP.RefreshVendorDealsUI()
        LIVE_PREVIEW=s
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-live-vendor-deals.png", "Deals")
    lua.execute("FP.Navigate('deals','disenchant');FP.RefreshVendorDealsUI()")
    render(host, out / f"ForeverProfit-{version}-live-disenchant-deals.png", "Deals")
    lua.execute("local f=AuctionHouseFrame.ForeverProfitDeals.disenchant;f.rows[1]:GetScript('OnEnter')(f.rows[1])")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-live-deal-tooltip.png")
    lua.execute("GameTooltip:Hide();LIVE_PREVIEW.complete();FP.RefreshVendorDealsUI();FP.RefreshAuctionScanProgress()")
    render(host, out / f"ForeverProfit-{version}-live-deals-completed.png", "Deals")
    print("Rendered live vendor/disenchant deals, provisional tooltip and completed handoff.")
    sys.exit(0)
if "--deal-rescan" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local s=DisenchantDealsFixture({{id=90001,buyout=200}})
        s.finish();FP.market.lastFullRequest=nil;ForeverProfitAccountDB.auctionScan=nil
        FP.Navigate('deals','disenchant')
        RESCAN_PREVIEW=s
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-equipment-scan-ready.png", "Deals")
    lua.execute("FP.RecheckDisenchantDeals();FP.RefreshAuctionScanProgress();FP.RefreshVendorDealsUI()")
    render(host, out / f"ForeverProfit-{version}-equipment-recheck-running.png", "Deals")
    lua.execute("""
        FP.CancelScan('Recheck stopped; previous prices kept. Retry when the AH is ready.')
        RESCAN_PREVIEW.items(key(90001,20),{})
        FP.DisenchantDealsTick();FP.RefreshVendorDealsUI()
    """)
    render(host, out / f"ForeverProfit-{version}-empty-deals-recheck-ready.png", "Deals")
    print("Rendered equipment scan, retained recheck rows and recovery from empty deals.")
    sys.exit(0)
if "--vendor-unit-deals" in sys.argv or "--deal-availability" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        FACTS[81001]={name='Light Leather',sell=100,class=7}
        FACTS[81002]={name='Silk Cloth',sell=150,class=7}
        FACTS[81003]={name='Elaborately Named Longbow of the Eagle',sell=800,class=2,level=20,gear=true}
        FACTS[81004]={name='Green Silk Pack',sell=500,class=1,level=20,gear=true}
        FACTS[81005]={name='Iron Bar',sell=300,class=7}
        VendorDealsFixture({{id=81001,quantity=100,buyout=9000},{id=81002,buyout=80},
            {id=81003,buyout=350},{id=81004,quantity=3,buyout=900},{id=81005,buyout=200}}).full()
        FP.Navigate('deals','vendor')
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-vendor-unit-deals.png", "Deals")
    lua.execute("Click(AuctionHouseFrame.ForeverProfitDeals.vendor.rows[2])")
    render(host, out / f"ForeverProfit-{version}-vendor-stack-unit.png", "Deals")
    lua.execute("Click(AuctionHouseFrame.ForeverProfitDeals.vendor.sort);FP.Navigate('deals','vendor',true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-vendor-unit-standalone.png")
    print("Rendered vendor buyout/sale/profit per item, stack requirements and saved sort selection.")
    if "--deal-availability" not in sys.argv:
        sys.exit(0)
if "--disenchant-unit-deals" in sys.argv or "--deal-availability" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local s=DisenchantDealsFixture({{id=90001,quantity=20,buyout=6000},
            {id=90002,buyout=400},{id=90003,buyout=310},{id=90004,buyout=250},
            {id=90005,buyout=275}})
        FACTS[90002]={name='Opaque Wand',quality=2,class=2,level=20,equip='INVTYPE_RANGED',gear=true,sell=100}
        FACTS[90003]={name='Alpha Tunic',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true,sell=100}
        FACTS[90004]={name='Elaborately Named Shoulder Armour of the Eagle',quality=2,class=4,level=20,equip='INVTYPE_SHOULDER',gear=true,sell=100}
        FACTS[90005]={name='Green Woollen Vest',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true,sell=100}
        s.finish();FP.Navigate('deals','disenchant')
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-disenchant-unit-deals.png", "Deals")
    lua.execute("Click(AuctionHouseFrame.ForeverProfitDeals.disenchant.rows[4])")
    render(host, out / f"ForeverProfit-{version}-disenchant-stack-unit.png", "Deals")
    lua.execute("FP.Navigate('deals','disenchant',true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-disenchant-unit-standalone.png")
    print("Rendered one-item DE costs, average-profit sorting, 100 projection and stack price context.")
    sys.exit(0)
if "--disenchant-tooltips" in sys.argv:
    lua.execute("DisenchantTooltipFixture();GameTooltip:SetBagItem(0,1)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-disenchant-bag-tooltip.png")
    lua.execute("GameTooltip:SetItemKey(200,25,0)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-disenchant-auction-tooltip.png")
    lua.execute("""
        FP.market.quotes[FP.KeyString(key(10978))]=nil
        FP.AccountPlanning().quotes[FP.KeyString(key(10978))]=nil
        GameTooltip:SetItemKey(200,25,0)
    """)
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-disenchant-missing-tooltip.png")
    lua.execute("save(10978,1000);SHIFT=true;GameTooltip:SetBagItem(0,1)")
    render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-disenchant-expanded-tooltip.png")
    print("Rendered bag and AH disenchant tooltips, missing prices and the expanded breakdown.")
    sys.exit(0)
if "--auction-buy" in sys.argv or "--scan-progress" in sys.argv:
    lua.execute("""
        BUY_SCENE=AuctionBuyFixture()
        local ah=AuctionHouseFrame
        for _,tab in ipairs(ah.Tabs) do tab:Hide() end -- The renderer draws the native bottom tabs.
        for i,row in ipairs(BUY_SCENE.listings) do row.buyoutAmount=6075+(i-1)*10 end
        BUY_SCENE.balance=50000
        -- Native geometry from the exported BuyFrame XML; native art is illustrative.
        for _,field in ipairs({'ItemBuyFrame','CommoditiesBuyFrame'}) do
            local page=ah[field];page:SetSize(610,438);page:SetPoint('TOPLEFT',178,-36)
            FP.Button(page,'Back',11,-9,110)
            FP.Label(page,'176 Available',465,-14,100,'GameFontNormal',FP.Palette.heading)
            FP.Button(page,'R',574,-9,24)
        end
        FP.Label(ah,'Search: green silk',212,-8,350)
        FP.Button(ah,'Search',651,-4,122)
        for i,name in ipairs({'Weapons','Armor','Containers','Consumables','Trade Goods','Ammo','Recipes','Quest Items','Miscellaneous'}) do
            FP.Button(ah,name,5,-45-(i-1)*28,163)
        end
        local page=ah.ItemBuyFrame
        FP.CreateItemIcon(page,46,20,-60):SetTexture(133646)
        FP.Label(page,'Green Silk Pack',82,-76,420,'GameFontNormalLarge',FP.Palette.positive)
        FP.Label(page,'Current Bid              Buyout Price                                    Quantity       Time Left',12,-137,575)
        for i=1,10 do
            local y=-163-(i-1)*23
            FP.Label(page,FP.MoneyText(6075+(i-1)*10),160,y,145)
            FP.Label(page,tostring(i==1 and 1 or i*2),428,y,45)
            FP.Label(page,i<6 and 'Long' or 'Very Long',500,y,90)
        end
        FP.Button(page,'Bid',350,-408,110);FP.Button(page,'Buyout',470,-408,125)
        BUY_SCENE.controls.quantity:SetText('5');FP.RefreshAuctionBuyControls()
    """)
    if "--scan-progress" in sys.argv:
        lua.execute("""
            FP.scanner.job={kind='full',phase='reading',count=50000,cursor=18500,pending={},attempt={}}
            CLOCK=CLOCK+1;FP.RefreshAuctionScanProgress()
        """)
        render(lua.globals().AuctionHouseFrame, out / f"ForeverProfit-{version}-scan-progress-buy.png", "Buy")
        lua.execute("""
            local targets={};for i=1,52 do targets[i]={itemID=10940} end
            FP.scanner.job={kind='targets',scope='recipes',targets=targets,done=18,failures=0,external={}}
            FP.OpenAuctionDeals('disenchant');CLOCK=CLOCK+1;FP.RefreshAuctionScanProgress()
        """)
        render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-scan-progress-paused.png", "Deals")
        lua.execute("""
            FP.scanner.job={kind='full',phase='waiting',sentAt=CLOCK-22,attempt={}}
            CLOCK=CLOCK+1;FP.RefreshAuctionScanProgress()
        """)
        render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-scan-progress-waiting.png", "Deals")
        lua.execute("""
            FP.scanner.job=nil
            FP.scanner.lateFull={kind='full',phase='waiting',sentAt=CLOCK-180,expires=CLOCK+720,
                passive=true,attempt={status='waiting in background'}}
            FP.scanner.fullFailure='Full AH response delayed; still listening in the background.'
            FP.scanner.message='Full AH response delayed; still listening in the background. Profession updates resumed. You can use a targeted scan or Stop.'
            FP.RefreshVendorDealsUI();CLOCK=CLOCK+1;FP.RefreshAuctionScanProgress()
        """)
        render(lua.globals().AuctionHouseFrame.ForeverProfitDeals, out / f"ForeverProfit-{version}-scan-progress-background.png", "Deals")
        print("Rendered the shared AH header while reading, paused, waiting and recovering in the background.")
        sys.exit(0)
    render(lua.globals().AuctionHouseFrame, out / f"ForeverProfit-{version}-auction-item-actions.png", "Buy")
    lua.execute("BUY_SCENE.start(3)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-auction-quantity.png")
    lua.execute("""
        FP.StopDealBuy();FP.dealBuyFrame:Hide()
        AuctionHouseFrame:SelectBrowseResult({itemKey=key(10940),minPrice=100})
        local page=AuctionHouseFrame.CommoditiesBuyFrame
        FP.Label(page,'Strange Dust',25,-72,280,'GameFontNormalLarge',FP.Palette.heading)
        FP.Label(page,'Quantity',35,-155,100);FP.Entry(page,158,-148,80,'5')
        FP.Label(page,'Unit price   '..FP.MoneyText(100),35,-200,250)
        FP.Label(page,'Total price  '..FP.CostText(500),35,-245,250)
        FP.Button(page,'Buy',98,-295,190)
        for i=1,12 do
            FP.Label(page,FP.MoneyText(100+(i-1)*5)..'          200',390,-60-(i-1)*23,210)
        end
    """)
    render(lua.globals().AuctionHouseFrame, out / f"ForeverProfit-{version}-auction-commodity-scan.png", "Buy")
    print("Rendered individual listing actions, quantity helper and commodity scan control.")
    sys.exit(0)
if "--shopping-groups" in sys.argv:
    lua.execute("""
        SHOPPING,SHOP_RECIPE=ShoppingLayoutFixture()
        SHOP_RECIPE.name,SHOP_RECIPE.outputID='Green Silk Pack',10
        SHOP_RECIPE.reagents={{itemID=60,quantity=5},{itemID=30,quantity=3},{itemID=40,quantity=1},{itemID=50,quantity=1}}
        local bolt=FP.db.recipes[1002];bolt.name,bolt.outputID,bolt.outputCount='Bolt of Silk Cloth',60,1
        bolt.reagents={{itemID=20,quantity=4}}
        FACTS[10]={name='Green Silk Pack'};FACTS[20]={name='Silk Cloth'};FACTS[30]={name='Heavy Leather'}
        FACTS[40]={name='Fine Thread'};FACTS[50]={name='Green Dye'};FACTS[60]={name='Bolt of Silk Cloth'}
        FP.sourceIndex=nil;FP.db.settings.buyOrCraft=true;FP.db.plan={[1001]=7}
        FP.market.vendors={[40]={unit=90,at=NOW},[50]={unit=100,at=NOW}}
        save(20,108,2000);save(30,260,2000);save(40,93,2000);save(50,125,2000);save(60,800,2000)
        TEST_INV[0]={{itemID=20,stackCount=4}};FP.CaptureBags()
        SHOPPING.selected='material:20';FP.Refresh()
    """)
    render(lua.globals().SHOPPING, out / f"ForeverProfit-{version}-shopping-grouped.png", "Shopping List")
    lua.execute("Click(SHOPPING.planRows[1])")
    render(lua.globals().SHOPPING, out / f"ForeverProfit-{version}-shopping-recipe.png", "Shopping List")
    lua.execute("""
        TEST_INV[0]={{itemID=20,stackCount=140},{itemID=30,stackCount=21},{itemID=40,stackCount=7},{itemID=50,stackCount=7}}
        SHOPPING.selected='material:20';FP.Refresh()
    """)
    render(lua.globals().SHOPPING, out / f"ForeverProfit-{version}-shopping-ready.png", "Shopping List")
    lua.execute("""
        SHOPPING,SHOP_RECIPE=ShoppingLayoutFixture();SHOP_RECIPE.reagents={}
        for i=1,40 do
            local id=10000+i;FACTS[id]={name='Crafting material '..i}
            SHOP_RECIPE.reagents[#SHOP_RECIPE.reagents+1]={itemID=id,quantity=i};save(id,10+i,1000)
        end
        FP.Refresh();SHOPPING.scroll:SetVerticalScroll(600);Click(SHOPPING.rows[2])
    """)
    render(lua.globals().SHOPPING, out / f"ForeverProfit-{version}-shopping-scrolled.png", "Shopping List")
    print("Rendered grouped shopping, recipe controls, ready materials and a long scrolled list.")
    sys.exit(0)
if "--deals-icons" in sys.argv:
    lua.execute("""
        NewAH();FP.ahAttached=nil
        local names={'Lesser Magic Wand','Green Silk Pack','Fine Leather Tunic','Greater Magic Wand',
            'Copper Shortsword','Elaborately Named Shoulder Armour of the Eagle'}
        local source={}
        for i,name in ipairs(names) do
            local id=81000+i;FACTS[id]={name=name,sell=500+i*100,class=7}
            source[#source+1]={id=id,quantity=2,buyout=500+i*20}
        end
        VendorDealsFixture(source).full();FP.Navigate('deals','vendor')
    """)
    host = lua.globals().AuctionHouseFrame.ForeverProfitDeals
    render(host, out / f"ForeverProfit-{version}-auction-vendor-deals.png", "Deals")
    lua.execute("Click(AuctionHouseFrame.ForeverProfitDeals.vendor.next)")
    render(host, out / f"ForeverProfit-{version}-auction-vendor-page2.png", "Deals")
    lua.execute("""
        local s=DisenchantDealsFixture({{id=90001,buyout=200},{id=90002,buyout=180},{id=90003,buyout=220}})
        FACTS[90002]={name='Opaque Wand',quality=2,class=2,level=20,equip='INVTYPE_RANGED',gear=true,sell=90}
        FACTS[90003]={name='Green Woollen Vest',quality=2,class=4,level=20,equip='INVTYPE_CHEST',gear=true,sell=90}
        s.finish();FP.Navigate('deals','disenchant')
        AuctionHouseFrame.ForeverProfitDeals.disenchant.buyQuantity:SetText('3')
    """)
    render(host, out / f"ForeverProfit-{version}-auction-disenchant-deals.png", "Deals")
    lua.execute("""
        local recipe=PlanningFixture();FP.AddToPlan(recipe.id,3);NewAH();FP.ahAttached=nil
        FP.Navigate('shopping')
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-shopping-icons.png", "Shopping List")
    lua.execute("FP.ShowTools('queue')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-queue-icons.png")
    lua.execute("InlineProfessionFixture();FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-material-icons.png", profession=True)
    lua.execute("SellingSideFixture();FP.OpenAuctionSelling('inventory');FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-selling-icons.png", "Selling tools")
    lua.execute("RecipeMarketFixture();FP.ShowRecipeMarket(165)")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-recipe-book-icons.png", "Buy recipes")
    print("Rendered native deal pages, pagination, shopping, crafting, profession materials, selling and recipe books.")
    sys.exit(0)
if "--selling-side" in sys.argv:
    lua.execute("SELL_SIDE,SELL_AH=SellingSideFixture()")
    render(lua.globals().SELL_SIDE, out / f"ForeverProfit-{version}-selling-side.png")
    lua.execute("Click(SELL_SIDE.filters)")
    render(lua.globals().SELL_SIDE, out / f"ForeverProfit-{version}-selling-side-filters.png")
    lua.execute("SELL_SIDE.filterMenu:Hide();SELL_SIDE.fpLayoutPanel.resize(356);SELL_SIDE.scrollbar:SetValue(8)")
    render(lua.globals().SELL_SIDE, out / f"ForeverProfit-{version}-selling-side-compact.png")
    print("Rendered selling inventory, filters and compact scrolling layout.")
    sys.exit(0)
if "--disenchant-buy" in sys.argv:
    lua.execute("""
        BUY_PREVIEW=DealBuyFixture();FP.Navigate('deals','disenchant',true)
        FP.frame.disenchantDeals.buyQuantity:SetText('3');FP.RefreshVendorDealsUI()
    """)
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-disenchant-buy-quantity.png")
    lua.execute("Click(FP.frame.disenchantDeals.buy);BUY_PREVIEW.responses()")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-disenchant-buy-ready.png")
    lua.execute("Click(FP.dealBuyFrame.buy)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-disenchant-buy-confirmation.png")
    lua.execute("BUY_PREVIEW.accept();BUY_PREVIEW.ack(101);BUY_PREVIEW.tick()")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-disenchant-buy-progress.png")
    lua.execute("VENDOR_PREVIEW=VendorBuyFixture(false);FP.Navigate('deals',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-vendor-buy-quantity.png")
    lua.execute("VENDOR_PREVIEW.start(3)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-vendor-buy-ready.png")
    lua.execute("VENDOR_PREVIEW=VendorBuyFixture(true);VENDOR_PREVIEW.start(5)")
    render(lua.globals().FP.dealBuyFrame, out / f"ForeverProfit-{version}-vendor-commodity-ready.png")
    print("Rendered both deal quantity panels, native-confirmation guidance and purchase progress.")
    sys.exit(0)
if "--full-scan-results" in sys.argv:
    lua.execute("""
        local state=FullMetadataFixture({{id=80001,buyout=50,quantity=3,ready=false},
            {id=80002,buyout=50,missingQuantity=true}})
        FACTS[80001].name='Light Leather';save(80002,900);state.finish()
        FP.Navigate('deals','vendor',true)
    """)
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-full-scan-partial-vendor.png")
    lua.execute("""
        local state=DisenchantDealsFixture({{id=90001,buyout=300},{id=80002,buyout=50}})
        FACTS[80002]={loading=true};state.finish();FP.Navigate('deals','disenchant',true)
    """)
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-full-scan-partial-disenchant.png")
    print("Rendered saved vendor/disenchant opportunities with partial scan coverage.")
    sys.exit(0)
if "--scan-isolation" in sys.argv:
    lua.execute("ScanIsolationFixture();assert(TestSendFullScan());FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-scan-paused.png", profession=True)
    lua.execute("CLOCK=CLOCK+31;NOW=NOW+31;FP.ScanTick();FP.Navigate('deals','disenchant',true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-full-scan-late-reply.png")
    lua.execute("FP.CancelScan();FP.FlushDeferredScanWork();FP.RefreshProfessionPrices()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-scan-resumed.png", profession=True)
    print("Rendered paused profession work, cancellable late response and resumed recipe details.")
    sys.exit(0)
if "--profession-list" in sys.argv:
    lua.execute("""
        local page,infos=CompactProfessionFixture()
        for _,info in ipairs(infos) do info.favorite=false end
        page:Init(page.professionInfo);page:SelectRecipe(infos[1])
        for _,row in ipairs(page.RecipeList.ScrollBox.rows) do
            local data=row.node:GetData()
            if data.categoryInfo then row.Label:SetTextColor(.88,.73,.44)
            elseif data.recipeInfo then
                row.Label:SetTextColor(.85,.88,.90)
                if data.recipeInfo.canSkillUp then
                    local c=({[0]={1,.65,.15},[1]={1,.85,.2},[2]={.3,.85,.35}})[data.recipeInfo.relativeDifficulty]
                    FP.Label(row,'^',0,-3,12,'GameFontNormalSmall',c)
                end
            end
        end
    """)
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-list.png", profession="Tailoring")
    print("Rendered compact profession list and skill recommendations with native tree data.")
    sys.exit(0)
if "--recipe-upgrade" in sys.argv:
    lua.execute("InlineProfessionFixture()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-inline-profession.png", profession=True)
    lua.execute("local f=ProfessionsFrame.CraftingPage.ForeverProfitInline;f.quantity:SetText('3');f.quantity:GetScript('OnTextChanged')()")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-inline-quantity.png", profession=True)
    lua.execute("ProfessionsFrame.CraftingPage.ForeverProfitInline.scroll:SetVerticalScroll(250)")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-inline-sales.png", profession=True)
    lua.execute("FP.professionFilter=nil;FP.search=nil;FP.onlyProfitable=false;FP.Navigate('recipes',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-recipe-icons.png")
    lua.execute("""
        local s=DisenchantDealsFixture({{id=90001,buyout=200},{id=90002,buyout=450},{id=90003,buyout=650}})
        FACTS[90002]={name='Shadowed Battle Axe',quality=2,class=2,level=20,gear=true,sell=100}
        FACTS[90003]={name='Blue silk robe',quality=3,class=4,level=20,gear=true,sell=100}
        s.finish();FP.Navigate('deals','disenchant',true)
        FP.frame.disenchantDeals.search:SetText('');FP.RefreshVendorDealsUI()
    """)
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-disenchant-deals.png")
    print("Rendered profession inset, quantity, sales, recipe icons and disenchanting deal layouts.")
    sys.exit(0)
if "--vendor-deals" in sys.argv:
    lua.execute("""
        local names={'Thick Leather','Cured Medium Hide','Heavy Leather Belt','Healing Potion','Fine Leather Boots','Lesser Moonstone','Silk Cloth'}
        local source={}
        for i,name in ipairs(names) do
            local id=80500+i
            FACTS[id]={name=name,sell=100+i*20,class=7,bind=0}
            source[#source+1]={id=id,quantity=i==3 and 1 or 5+i,buyout=(i==3 and 1 or 5+i)*(30+i*12)}
        end
        local s=VendorDealsFixture(source);s.full();FP.Navigate('deals',nil,true)
        FP.frame.deals.search:SetText('');FP.frame.deals.minimum:SetText('0');FP.RefreshVendorDealsUI()
    """)
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-vendor-deals.png")
    lua.execute("FP.ahOpen=false;FP.RefreshVendorDealsUI()")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-vendor-deals-offline.png")
    sys.exit(0)
if "--navigation" in sys.argv:
    lua.execute("FirstSaleFixture();FP.ahOpen=false;AuctionHouseFrame:Hide();FP.Navigate('recipes',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-recipes.png")
    lua.execute("FP.Navigate('shopping',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-shopping.png")
    lua.execute("FP.Navigate('settings',nil,true)")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-settings.png")
    lua.execute("AuctionHouseFrame:Show();FP.ahOpen=true;FP.ShowRecipeMarket(165)")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-menu-buy-recipes.png", "Buy recipes")
    lua.execute("FP.ShowPlanner('budget')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-planning.png")
    lua.execute("FP.ShowTools('queue')")
    render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-queue.png")
    for section in ("stock", "history", "professions", "selling"):
        lua.execute(f"FP.Navigate('{section}',nil,true)")
        render(lua.globals().FP.frame, out / f"ForeverProfit-{version}-menu-{section}.png")
    lua.execute("PayoutFixture()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-selling-menu.png", "Selling tools")
    sys.exit(0)
if "--profession-source" in sys.argv:
    lua.execute("""
        SOURCE_PREVIEW=ProfessionSourceFixture();SOURCE_PREVIEW.link()
        local page=SOURCE_PREVIEW.page
        FP.Label(page.SchematicForm,'Linked player only recipe',14,-35,330,'GameFontNormalLarge')
    """)
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-linked-profession-preview.png", profession=True)
    lua.execute("""
        local s=SOURCE_PREVIEW
        s.frame:Hide();s.source(false);s.frame:Show();s.frame:SetProfessionInfo(s.info(),true);s.flush()
        for _,child in ipairs(s.page.SchematicForm.children) do child:Hide() end
        FP.Label(s.page.SchematicForm,s.page.SchematicForm:GetRecipeInfo().name,14,-35,330,'GameFontNormalLarge')
        FP.SetProfessionProfitable(true);s.flush()
    """)
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-own-profession-restored-preview.png", profession=True)
    print("Rendered linked profession and restored personal profession from native Init regression.")
    raise SystemExit(0)
if "--first-sale" in sys.argv:
    lua.execute("""
        FIRST_RECIPE,FIRST_TIP=FirstSaleFixture()
        FP.onlyProfitable=true;FP.scanner.message='First-sale profit is shown; lost deposits are compared separately.'
        FP.Refresh()
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-first-sale-preview.png", "Recipes")
    lua.execute("FIRST_TIP:SetBagItem(0,1)")
    render(lua.globals().FIRST_TIP, out / f"ForeverProfit-{version}-first-sale-bag-preview.png")
    lua.execute("""
        local info={recipeID=FIRST_RECIPE.id,name=FIRST_RECIPE.name,learned=true,professionID=165,
            categoryID=101,difficulty=1,maxTrivialLevel=100}
        NewFilterProfessionUI({info});FP.SetProfessionProfitable(true)
        local panel=ProfessionsFrame.CraftingPage.ForeverProfitDetails
        panel.quantity:SetText('2');panel.quantity:GetScript('OnEnterPressed')(panel.quantity)
    """)
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-first-sale-profession-preview.png", profession=True)
    lua.execute("Click(ProfessionsFrame.CraftingPage.ForeverProfitDetails.tabs[4])")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-first-sale-checks-preview.png", profession=True)
    print("Rendered first-sale AH profit, profession details/checks and compact bag tooltip.")
    raise SystemExit(0)
if "--mailbox-cancel" in sys.argv:
    lua.execute("""
        MailboxGoldFixture();OWNED[1].buyoutAmount=40000;OWNED[2].buyoutAmount=24000
        FP.RecordAuction(701,{itemID=100,itemKey=key(100,20),quantity=1,buyout=40000,deposit=200,commodity=false})
        FP.RecordAuction(702,{itemID=100,itemKey=key(100,20),quantity=1,buyout=24000,deposit=120,commodity=false})
        events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
        TEST_MAIL={{kind='seller',name='Crafted Belt',subject='Auction successful: Crafted Belt',count=1,
            bid=40000,cut=2000,deposit=200,money=38200,expires=NOW+86400,items={}},
            {subject='Gold from a friend',money=1000,expires=NOW+86400,items={}}}
        events.dispatch(nil,'MAIL_INBOX_UPDATE');events.dispatch(nil,'MAIL_CLOSED');NOW=NOW+180;CLOCK=CLOCK+180
        FP.db.sellSettings.payoutsOnly=true;FP.RefreshSellingUI()
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-mailbox-gold-preview.png", "Selling tools")
    lua.execute("AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSellSide, out / f"ForeverProfit-{version}-mailbox-side-preview.png")
    lua.execute("""
        local state=CancelBatchFixture();state.fees[1001]=50
        FP.RecordAuction(1001,{itemID=100,itemKey=key(100,20),quantity=1,buyout=400,deposit=20,commodity=false})
        FP.ShowCancelAll(OWNED[1])
    """)
    render(lua.globals().FP.cancelReview, out / f"ForeverProfit-{version}-cancel-review-preview.png")
    lua.execute("""
        Click(FP.cancelReview.start);table.remove(OWNED,1);events.dispatch(nil,'AUCTION_CANCELED',1001)
        CLOCK=CLOCK+1;NOW=NOW+1;FP.CancelBatchTick();FP.RefreshSellingUI()
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-cancel-progress-preview.png", "Selling tools")
    print("Rendered mailbox versus pending gold, batch review and cancellation progress.")
    raise SystemExit(0)
if "--incoming" in sys.argv:
    lua.execute("""
        PayoutFixture();FP.db.sellSettings.payoutsOnly=true
        OWNED[1].buyoutAmount=24000;OWNED[2].buyoutAmount=18000
        FP.RecordAuction(701,{itemID=100,itemKey=key(100,20),quantity=1,buyout=24000,deposit=200,commodity=false})
        FP.RecordAuction(702,{itemID=100,itemKey=key(100,20),quantity=1,buyout=18000,deposit=100,commodity=false})
        OWNED[4]={auctionID=704,itemKey=key(101),quantity=4,buyoutAmount=400,status=1,timeLeftSeconds=900}
        FP.RecordAuction(704,{itemID=101,itemKey=key(101),quantity=12,buyout=4800,deposit=120,commodity=true})
        events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');FP.RefreshSellingUI()
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-incoming-total-preview.png", "Selling tools")
    lua.execute("FP.ShowSellingTools('inventory')")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-incoming-bags-preview.png", "Selling tools")
    lua.execute("AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitSellSide, out / f"ForeverProfit-{version}-incoming-side-preview.png")
    lua.execute("""
        MailReconcileFixture();FineLeatherFixture();FP.purchaseMailAudit=nil
        local _,char=FP.InventoryDB();char.purchases={[2318]={quantity=6,at=NOW-3600}}
        TEST_INV[0]={{itemID=4231,stackCount=3},{itemID=2320,stackCount=4}};FP.CaptureBags()
        FP.ShowWorkflow()
    """)
    render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-automatic-mail-check-preview.png")
    lua.execute("""
        events.dispatch(nil,'MAIL_SHOW');NOW=NOW+2;CLOCK=CLOCK+2;FP.PurchaseTick()
        events.dispatch(nil,'MAIL_INBOX_UPDATE');events.dispatch(nil,'MAIL_CLOSED');FP.RefreshWorkflowUI()
    """)
    render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-automatic-mail-recovery-preview.png")
    print("Rendered sold totals, native selling summary and automatic mail reminder recovery.")
    raise SystemExit(0)
if "--mail-reminder" in sys.argv:
    lua.execute("""
        FineLeatherFixture();FP.ConfirmShoppingPurchase(783,3);FP.ConfirmShoppingPurchase(2318,6)
        TEST_INV[0]={{itemID=2320,stackCount=4},{itemID=4289,stackCount=3}};FP.CaptureBags()
        FP.ShowTools('stock');FP.toolsFrame.search:SetText('Light Leather');Click(FP.toolsFrame.rows[1])
    """)
    render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-mail-reminder-preview.png")
    lua.execute("Click(FP.toolsFrame.clearIncoming);FP.ShowWorkflow()")
    render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-leather-next-step-preview.png")
    print("Rendered mail reminder recovery and the recalculated Light Leather shopping step.")
    raise SystemExit(0)
if "--recipe-filter" in sys.argv:
    lua.execute("""
        local recipe=RecipeMarketFixture();local db=FP.RecipeMarketDB()
        recipe.name='Guardian Belt';db.items[900].name='Pattern: Guardian Belt';SaveRecipeOffer(6000)
        local other=FP.Copy(recipe);other.id=556;other.name="Hillman's Cloak";FP.db.catalog[556]=other
        FACTS[901]={name="Pattern: Hillman's Cloak",class=9}
        db.items[901]={itemID=901,name=FACTS[901].name,recipeID=556,professionID=165};SaveRecipeOffer(18000,1,901)
        FACTS[902]={name='Pattern: Dark Leather Gloves',class=9}
        db.items[902]={itemID=902,name=FACTS[902].name,recipeID=555,professionID=165,absentAt=NOW};SaveRecipeOffer(1,1,902)
        FACTS[903]={name='Pattern: Heavy Leather Gloves',class=9}
        db.items[903]={itemID=903,name=FACTS[903].name,professionHint=165};SaveRecipeOffer(4000,1,903)
        db.lastBrowse,db.unresolved=NOW,1
        FP.ShowRecipeMarket(165);local f=AuctionHouseFrame.ForeverProfitRecipeMarket.panel
        f.controls.learn.available:SetChecked(true);Click(f.controls.learn.available);Click(f.rows[1])
    """)
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-available-recipes-preview.png", "Buy recipes")
    lua.execute("NOW=NOW+FP.db.settings.maxAge+1;FP.RefreshRecipeMarketUI()")
    render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-available-recipes-empty-preview.png", "Buy recipes")
    print("Rendered Available on AH filter with matching and empty results.")
    raise SystemExit(0)
# The user's illustrative shoulders example, plus the existing UI test scene.
# These sample prices are only for this renderer and never ship with the addon.
lua.execute("""
    AuctionHouseFrame:Show();FP.ahOpen=true
    local records=FP.db.recipes
    records[71]={id=71,name='Test Leatherworking Craft',outputID=710,outputCount=1,
        reagents={{itemID=720,quantity=5},{itemID=730,quantity=2}}}
    FACTS[710]={name='Leatherworking Output',sell=200};FACTS[720]={name='Leather',sell=2};FACTS[730]={name='Thread',sell=1}
    save(710,2000,100);save(720,100,100);save(730,25,100);FP.market.vendors[730]={unit=10,at=time()}
    records[9001]={id=9001,name='Example Crafted Shoulders',outputID=11,outputCount=1,
        reagents={{itemID=21,quantity=1}}}
    TestRecipes(records)
    FACTS[11]={name='Example Crafted Shoulders',class=4,level=25,sell=1900}
    FACTS[21]={name='Shoulder Materials'}
    save(11,2000,10,25);save(21,1000,100)
    FP.db.settings.batch=1;FP.db.settings.failedListings=1
    FP.SetDepositOverride(FP.db.recipes[9001],FP.db.settings,100)
    FP.selectedID=9001;FP.scanner.message='Example prices: compare vendor and AH proceeds, including a failed listing.'
""")
lua.execute("FP.ShowWindow('recipes')")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-recipes-preview.png", "Recipes")
lua.execute("FP.ShowWindow('shopping')")
render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-shopping-preview.png", "Shopping List")
lua.execute("FP.ShowProfessions()")
render(lua.globals().FP.professionsFrame, out / f"ForeverProfit-{version}-professions-preview.png")
lua.execute("FP.ShowSelling(9001)")
render(lua.globals().FP.sellingFrame, out / f"ForeverProfit-{version}-selling-preview.png")
lua.execute("FP.ShowSettings()")
render(lua.globals().FP.settingsFrame, out / f"ForeverProfit-{version}-settings-preview.png")
print("Rendered both tabs, professions, selling comparison and settings from actual addon frame geometry.")

lua.execute("""
    local infos={}
    for _,id in ipairs({9001,71}) do
        local r=FP.db.recipes[id];infos[#infos+1]={recipeID=id,name=r.name,learned=true}
    end
    NewProfessionUI(infos);FP.AttachProfessionUI()
    local form=ProfessionsFrame.CraftingPage.SchematicForm
    FP.Label(form,'Native recipe and crafting controls',18,-18,330,'GameFontNormal')
    FP.Label(form,'Example Crafted Shoulders',18,-62,330,'GameFontNormalLarge')
    FP.Label(form,'The existing crafting interface stays here.\\n\\nSelect a recipe on the left to update its pricing panel.',18,-100,300)
""")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-native-profession-preview.png", profession=True)
print("Rendered native profession rows and attached price panel; base profession artwork is approximated.")
lua.execute("ProfessionsFrame.CraftingPage.SchematicForm:Init({recipeID=71,name='Test Leatherworking Craft',learned=true});FP.Refresh()")
for index, name in ((2, "materials"), (3, "shopping"), (4, "checks")):
    lua.execute(f"FP.db.plan[71]=3;Click(ProfessionsFrame.CraftingPage.ForeverProfitDetails.tabs[{index}])")
    render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-{name}-preview.png", profession=True)
lua.execute("ProfessionsFrame:Hide()")

# Reproduce the reported vendor-loss / AH-profit discrepancy with the corrected display.
lua.execute("""
    local records=FP.db.recipes
    records[9002]={id=9002,name='Guardian Belt',outputID=9002,outputCount=1,
        reagents={{itemID=9003,quantity=1}}}
    TestRecipes(records)
    FACTS[9002]={name='Guardian Belt',class=4,level=34,sell=1592}
    FACTS[9003]={name='Example materials'}
    save(9002,4900,10,34);save(9003,3498,100)
    FP.db.settings.batch=5;FP.db.settings.failedListings=1
    FP.selectedID=9002;FP.search='gua';FP.onlyProfitable=true
    FP.scanner.message='Guardian Belt example: first-sale AH profit; deposit pending.'
    FP.ShowWindow('recipes')
    for _,child in ipairs(AuctionHouseFrame.ForeverProfitRecipes.children) do
        if child.kind=='EditBox' and child:GetWidth()==140 then child:SetText('gua') end
    end
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-guardian-profit-preview.png", "Recipes")
print("Rendered the Guardian Belt profit regression example.")

# Simulated client quotes, only for demonstrating the automatic deposit UI.
lua.execute("""
    UnitGUID=function() return 'preview-auctioneer' end
    FACTS[3371]={sell=1};FACTS[2320]={sell=2};FACTS[2589]={sell=13}
    C_AuctionHouse.CalculateCommodityDeposit=function(id,duration,quantity)
        return math.max(1,math.floor((FACTS[id] and FACTS[id].sell or 0)*quantity*({.05,.2,.6})[duration]))
    end
    FP.BeginDepositVisit()
    for _=1,100 do
        FP.DepositCalibrationTick()
        if not FP.depositCalibration.tasks and FP.depositCalibration.nextRun>GetTime() then break end
    end
    FP.scanner.message='Example: automatic deposit estimate from sampled client quotes.'
    FP.Refresh()
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipes, out / f"ForeverProfit-{version}-automatic-deposit-preview.png", "Recipes")
lua.execute("FP.ShowSelling(9002)")
render(lua.globals().FP.sellingFrame, out / f"ForeverProfit-{version}-deposit-details-preview.png")
lua.execute("""
    SellingFixture();AuctionHouseFrame:Show();FP.ahOpen=true;FP.ShowSellingTools('inventory')
    FP.scanner.message='Bag prices refreshed. Select an item to see its sale options.';FP.Refresh()
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-selling-tools-preview.png", "Selling tools")
lua.execute("""
    OWNED={{auctionID=701,itemKey=key(100,20),buyoutAmount=400,quantity=1,status=0,timeLeftSeconds=3600},
        {auctionID=702,itemKey=key(101),buyoutAmount=480,quantity=12,status=0,timeLeftSeconds=21600}}
    FP.RecordCompetition(key(100,20),false,{{unit=400,quantity=1,own=true,auctionID=701,competitorQuantity=0},
        {unit=350,quantity=4,competitorQuantity=4}})
    FP.RecordCompetition(key(101),true,{{unit=40,quantity=12,own=true,auctionID=702,competitorQuantity=0},
        {unit=30,quantity=50,competitorQuantity=50},{unit=40,quantity=10,competitorQuantity=10}})
    C_AuctionHouse.CanCancelAuction=function() return true end
    C_AuctionHouse.GetCancelCost=function() return 0 end
    FP.ShowSellingTools('listed');FP.scanner.message='2 auctions checked. Review cheaper competition below.';FP.Refresh()
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-listed-auctions-preview.png", "Selling tools")
lua.execute("""
    PayoutFixture();FP.db.sellSettings.payoutsOnly=true
    OWNED[1].timeLeftSeconds=25*60+12;OWNED[2].timeLeftSeconds=7*60+38
    OWNED[#OWNED+1]={auctionID=704,itemKey=key(101),quantity=8,buyoutAmount=320,status=1,timeLeftSeconds=0}
    OWNED[#OWNED+1]={auctionID=705,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1}
    OWNED[#OWNED+1]={auctionID=706,itemKey=key(101),quantity=20,buyoutAmount=800,status=1,timeLeft=0}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    FP.scanner.message='Sold listings: delivery countdowns from the auction house.'
    AuctionHouseFrame.ForeverProfitSelling.selected=FP.PayoutIdentity(OWNED[1]);FP.Refresh()
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-sold-payouts-preview.png", "Selling tools")
lua.execute("AuctionHouseFrame.ForeverProfitSelling.selected=FP.PayoutIdentity(OWNED[4]);FP.RefreshSellingUI()")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-payout-due-preview.png", "Selling tools")
lua.execute("FP.ShowSellSettings()")
render(lua.globals().FP.sellSettingsFrame, out / f"ForeverProfit-{version}-selling-options-preview.png")
lua.execute("""
    FP.sellSettingsFrame:Hide();SellingFixture();FACTS[100].quality=2
    FACTS[10940]={name='Strange Dust',sell=1};FACTS[10939]={name='Greater Magic Essence',sell=1}
    FACTS[10978]={name='Small Glimmering Shard',sell=1}
    save(10940,100,100);save(10939,400,100);save(10978,1000,100)
    C_SpellBook=nil;FP.ShowSellingTools('inventory')
    FP.scanner.message='Bag and disenchant material prices refreshed.'
    AuctionHouseFrame.ForeverProfitSelling.selected=FP.KeyString(key(100,20));FP.Refresh()
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-disenchant-preview.png", "Selling tools")
lua.execute("AuctionHouseFrame.ForeverProfitSelling.content.parent:SetVerticalScroll(240)")
render(lua.globals().AuctionHouseFrame.ForeverProfitSelling, out / f"ForeverProfit-{version}-disenchant-materials-preview.png", "Selling tools")
lua.execute("""
    TestRecipes({[1]={id=1,name='Crafted Belt',outputID=100,outputCount=1,reagents={{itemID=101,quantity=2}}}})
    local info={recipeID=1,name='Crafted Belt',learned=true}
    NewProfessionUI({info});FP.professionOpen=true;FP.AttachProfessionUI()
    FP.scanner.message='Recipe and disenchant material prices refreshed.'
    ProfessionsFrame.CraftingPage.SchematicForm:Init(info);FP.RefreshProfessionPrices()
""")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-disenchant-preview.png", profession=True)
lua.execute("""
    ProfitFilterFixture();FP.scanner.message='Example prices loaded. Profitable filters this native recipe list.'
    local form=ProfessionsFrame.CraftingPage.SchematicForm
    FP.Label(form,'Native recipe and crafting controls',18,-18,330,'GameFontNormal')
    FP.Label(form,'Select a matching recipe to craft or plan it.',18,-62,330)
    FP.RefreshProfessionPrices()
""")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profit-filter-off-preview.png", profession=True)
lua.execute("FP.SetProfessionProfitable(true)")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profit-filter-on-preview.png", profession=True)
lua.execute("NATIVE_SEARCH='Loss';ProfessionsFrame.CraftingPage.RecipeList.SearchBox:SetText('Loss');ProfessionsFrame.CraftingPage:Init(ProfessionsFrame.CraftingPage.professionInfo)")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profit-filter-empty-preview.png", profession=True)
print("Rendered automatically calculated deposits and the scrollable Selling breakdown.")
lua.execute("""
    local final=EconomyFixture()
    FACTS[200]={name='Crafted Leather Shoulders',sell=50};FACTS[20]={name='Cured Light Hide',sell=10}
    FACTS[30]={name='Light Hide',sell=5}
    TEST_INV[0]={{itemID=30,stackCount=1}};FP.CaptureBags()
    local db,char=FP.InventoryDB()
    char.sources.bank={items={[30]=6,[20]=2},transferable={[30]=6,[20]=2},at=NOW-3600,complete=true}
    char.sources.mail={items={[30]=3},transferable={[30]=3},at=NOW-1200,complete=true}
    db.characters.Alt={name='Bankkeeper',sources={bags={items={[30]=8},transferable={[30]=8},at=NOW-7200,complete=true}}}
    FP.db.plan={[1001]=1};FP.ShowTools('stock');FP.toolsFrame.search:SetText('');FP.RefreshToolsUI();Click(FP.toolsFrame.rows[2])
""")
render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-stock-preview.png")
lua.execute("""
    FP.RecordPurchase(20,6,180,'AH purchase invoice');FP.RecordCraft(FP.db.recipes[1001],2)
    FP.RecordAuction(1,{itemID=200,quantity=1,buyout=300,deposit=5})
    FP.ObserveInvoices({{kind='seller',name='Crafted Leather Shoulders',subject='Auction successful',player='Customer',
        cod=0,bid=300,cut=15,deposit=5,count=1,expires=NOW+86400,items={}}})
    FP.RecordAuction(2,{itemID=200,quantity=1,buyout=300,deposit=5,cancelFee=0})
    FP.RecordAuctionFailure(2,'Cancelled');FP.ShowTools('profit');Click(FP.toolsFrame.rows[1])
""")
render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-history-preview.png")
lua.execute("FP.db.plan={[1001]=1};FP.ShowTools('queue');Click(FP.toolsFrame.rows[1])")
render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-craft-queue-preview.png")
lua.execute("""
    FP.toolsFrame:Hide();FP.ahOpen=false;FP.ShowWindow('shopping')
""")
render(lua.globals().FP.frame.shopping, out / f"ForeverProfit-{version}-stored-shopping-preview.png", "Shopping List")
print("Rendered stored inventory, actual profit history, prerequisite queue and shopping integration.")

lua.execute("""
    PlanningFixture();local session=FP.StartGathering();session.name='Wetlands skinning';session.started=NOW-1800
    FP.RecordGathered(30,42);FP.RecordGathered(20,8);CLOCK=CLOCK+1800;FP.GatheringTick()
    FP.RecordSale(30,10,250,12,FP.LedgerTake(30,10),'AH sale invoice')
    FP.ShowPlanner('gather');Click(FP.plannerFrame.rows[1])
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-gathering-preview.png")
lua.execute("""
    local final,intermediate=PlanningFixture();local db=FP.AccountPlanning()
    db.characters.CrafterAlt={name='Hideworker',at=NOW-3600,professions={[165]={active=true}},recipes={[1002]=FP.Copy(intermediate)}}
    FP.db.recipes[1002]=nil;db.revision=db.revision+1;FP.sourceIndex=nil
    FP.db.plan={[1001]=3};FP.ShowPlanner('alts')
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-alt-crafting-preview.png")
lua.execute("""
    PlanningFixture();FP.plannerResults={budget=FP.GenerateBudgetPlan({budget=10000,keep=10000,maxCrafts=3,slowPercent=25})}
    FP.ShowPlanner('budget');FP.plannerFrame.controls.budget.keep:SetText('1')
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-budget-preview.png")
lua.execute("""
    local final=PlanningFixture()
    for i=1,8 do NOW=NOW+1801;CLOCK=CLOCK+1801;save(200,800+i*70);save(30,12+i*2);FP.RecordRecipeChart(final) end
    FP.ShowPlanner('charts',final)
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-charts-preview.png")
lua.execute("""
    local final,intermediate=PlanningFixture()
    final.difficulty=0;final.maxTrivialLevel=160;final.numSkillUps=1;final.skillUp=true
    intermediate.difficulty=1;intermediate.maxTrivialLevel=150;intermediate.numSkillUps=1;intermediate.skillUp=true
    FP.plannerResults={level=FP.GenerateLevelPlan({professionID=165,target=145,medium=.75,easy=.25})}
    FP.ShowPlanner('level');FP.plannerFrame.controls.level.target:SetText('145');Click(FP.plannerFrame.rows[1])
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-levelling-preview.png")
lua.execute("""
    local final=PlanningFixture();local recipe=FP.Copy(final);recipe.id=555;recipe.name='Example Unlearned Leather Recipe';recipe.learned=false
    recipe.sourceText='Source: profession trainer. Requires Leatherworking 150.';recipe.at=NOW;FP.db.catalog[555]=recipe
    FP.db.learningCosts[555]={cost=2500,source='Trainer: example visit',at=NOW-1800,requiredSkill='Leatherworking',requiredRank=150,requiredLevel=20}
    FP.ShowPlanner('learn');Click(FP.plannerFrame.rows[1])
""")
render(lua.globals().FP.plannerFrame, out / f"ForeverProfit-{version}-unlearned-recipes-preview.png")
print("Rendered all six planning tools with illustrative data.")

lua.execute("""
    local recipe=RecipeMarketFixture();recipe.name='Guardian Belt';FACTS[200].name='Guardian Belt'
    FACTS[900].name='Pattern: Guardian Belt';FP.RecipeMarketDB().items[900].name=FACTS[900].name
    FACTS[20].name='Cured Light Hide';FACTS[30].name='Light Hide'
    SaveRecipeOffer(6000);FP.RecipeMarketDB().lastBrowse=NOW-120;FP.RecipeMarketDB().unresolved=1
    for i,spec in ipairs({{"Hillman's Cloak",18000},{'Dark Leather Gloves',12000}}) do
        local id,patternID=555+i,900+i
        local r=FP.Copy(recipe);r.id=id;r.name=spec[1];FP.db.catalog[id]=r
        FACTS[patternID]={name='Pattern: '..spec[1],class=9,subclass=1}
        FP.RecipeMarketDB().items[patternID]={itemID=patternID,name=FACTS[patternID].name,recipeID=id,professionID=165}
        SaveRecipeOffer(spec[2],1,patternID)
    end
    FACTS[903]={name='Pattern: Heavy Leather Gloves',class=9,subclass=1}
    FP.RecipeMarketDB().items[903]={itemID=903,name=FACTS[903].name,professionHint=165}
    SaveRecipeOffer(4000,1,903)
    FP.scanner.message='Recipe prices refreshed. Select a pattern to review the investment.'
    FP.ShowRecipeMarket(165);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1])
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-recipe-investment-preview.png", "Buy recipes")
lua.execute("AuctionHouseFrame.ForeverProfitRecipeMarket.panel.scroll:SetVerticalScroll(155)")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-recipe-investment-details-preview.png", "Buy recipes")
lua.execute("Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[4])")
render(lua.globals().AuctionHouseFrame.ForeverProfitRecipeMarket, out / f"ForeverProfit-{version}-recipe-investment-missing-preview.png", "Buy recipes")
print("Rendered AH recipe investment, payback and unresolved-data views with illustrative data.")

lua.execute("""
    ShoppingFlowFixture();FP.plannerFrame:Hide();FP.queueCraftRun=nil
    FACTS[20].name='Light Leather';FP.db.recipes[1001].name='Handstitched Leather Boots'
    FP.ShowWindow('shopping')
    C_AuctionHouse.ConfirmCommoditiesPurchase(20,2);events.dispatch(nil,'COMMODITY_PURCHASED',20,2)
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-shopping-partial-preview.png", "Shopping List")
lua.execute("C_AuctionHouse.ConfirmCommoditiesPurchase(20,4);events.dispatch(nil,'COMMODITY_PURCHASED',20,4)")
render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-shopping-bought-preview.png", "Shopping List")
lua.execute("""
    FP.mailOpen=true
    TEST_MAIL={{kind='buyer',name='Light Leather',subject='Auction won',player='Seller',bid=600,count=6,
        expires=NOW+30*86400,items={{itemID=20,quantity=6}}}}
    FP.CaptureMail();TEST_MAIL={};TEST_INV[0]={{itemID=20,stackCount=6}}
    events.dispatch(nil,'BAG_UPDATE_DELAYED')
""")
render(lua.globals().AuctionHouseFrame.ForeverProfitShopping, out / f"ForeverProfit-{version}-shopping-ready-preview.png", "Shopping List")
lua.execute("FP.ShowTools('queue')")
render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-queue-ready-preview.png")
lua.execute("""
    local info={recipeID=1001,name='Handstitched Leather Boots',learned=true}
    NewProfessionUI({info});FP.AttachProfessionUI();FP.nativeProfessionPage.ForeverProfitDetails.mode='shopping'
    FP.RefreshProfessionPrices()
""")
render(lua.globals().ProfessionsFrame, out / f"ForeverProfit-{version}-profession-shopping-ready-preview.png", profession=True)
print("Rendered partial purchases, collected shopping checkmarks and the craft buttons.")

lua.execute("""
    WorkflowFixture();FACTS[20].name='Light Leather';FACTS[200].name='Handstitched Leather Boots'
    FP.db.recipes[1001].name='Handstitched Leather Boots';NOW=NOW+22000
    FP.ShowWorkflow()
""")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-scan-preview.png")
lua.execute("save(20,100,100);save(200,1000,100);FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-buy-preview.png")
lua.execute("FP.ConfirmShoppingPurchase(20,6);FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-collect-preview.png")
lua.execute("FP.WorkflowAction(FP.WorkflowState())")
render(lua.globals().FP.toolsFrame, out / f"ForeverProfit-{version}-guide-incoming-stock-preview.png")
lua.execute("FP.MatchShoppingPurchase(20,6);TEST_INV[0]={{itemID=20,stackCount=6}};FP.CaptureBags();FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-craft-preview.png")
lua.execute("FP.RecordCraft(FP.db.recipes[1001],2);TEST_INV[0]={{itemID=200,stackCount=2}};FP.CaptureBags();FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-sell-preview.png")
lua.execute("FP.RecordAuction(8000,{itemID=200,itemKey=key(200),quantity=2,deposit=10});FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-done-preview.png")
print("Rendered the persistent guide through every stage with illustrative data.")

lua.execute("""
    local recipe=WorkflowFixture();FP.db.plan={[1001]=1}
    recipe.reagents={{itemID=10,quantity=2},{itemID=20,quantity=1},{itemID=30,quantity=3}}
    FACTS[10]={name='Medium Leather',sell=1};FACTS[20].name='Coarse Thread';FACTS[30].name='Light Hide'
    save(10,100,50);FP.market.vendors[20]={unit=1,at=NOW}
    FP.ConfirmShoppingPurchase(10,2);FP.ShowWorkflow()
""")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-ah-first-preview.png")
lua.execute("FP.ConfirmShoppingPurchase(30,3);FP.RefreshWorkflowUI()")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-vendor-last-preview.png")
lua.execute("""
    local catalog=FP.vendorCatalog
    local recipe,state=VendorFixture();FP.vendorCatalog=catalog
    FP.db.plan={[1001]=1};recipe.reagents={{itemID=2320,quantity=3},{itemID=2604,quantity=2}}
    FACTS[2320]={name='Coarse Thread',sell=2};FACTS[2604]={name='Red Dye',sell=12}
    FP.market.vendors[2320]={unit=10,at=NOW};FP.market.vendors[2604]={unit=50,at=NOW}
    state.x,state.y=0.53,0.80
    FP.ShowWorkflow()
""")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-vendor-map-preview.png")
lua.execute("FP.WorkflowAction(FP.WorkflowState())")
render(lua.globals().FP.workflowFrame, out / f"ForeverProfit-{version}-guide-vendor-marked-preview.png")
lua.execute("RestoreVendorEnvironment()")
lua.execute("BagTooltipFixture();GameTooltip:SetBagItem(0,1)")
render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-bag-craft-tooltip-preview.png")
lua.execute("SHIFT=true;GameTooltip:SetBagItem(0,1)")
render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-bag-expanded-tooltip-preview.png")
lua.execute("""
    BagTooltipFixture();FP.db.recipes={};FACTS[600]={name='Light Leather',sell=15}
    TEST_INV[0]={{itemID=600,stackCount=8,hyperlink='item:600'}};save(600,100,100)
    GameTooltip:SetBagItem(0,1)
""")
render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-bag-unknown-cost-preview.png")
print("Rendered bag pricing, expanded materials, unknown costs and the AH-before-vendor guide.")

def render_workspace(width, height):
    """Composite actual addon controls at the packing controller's live rectangles."""
    lua.execute(f"LayoutFixture({width},{height})")
    ah, profession = lua.globals().AuctionHouseFrame, lua.globals().ProfessionsFrame
    fp = lua.globals().FP
    scene = Image.new("RGB", (width*SCALE, height*SCALE), "#27332c")
    draw = ImageDraw.Draw(scene)
    draw.text((16*SCALE, 3*SCALE), "OFFLINE LAYOUT — actual controls and calculated placement; native art approximated", font=font(11), fill="#d1d7cf")
    details = profession.CraftingPage.ForeverProfitDetails
    detail_shown = details["shown"]
    details["shown"] = False
    layers = [(ah.ForeverProfitRecipes, ah, "Recipes", "Auction house"), (profession, profession, None, "Leatherworking")]
    panels = [p for _,p in fp.layout.panels.items()]
    for p in panels:
        frame = p.frame
        if frame["shown"] or (p.id == "profession" and detail_shown):
            layers.append((frame, frame, None, p.title))
    for index, (content, bounds_frame, tab, title) in enumerate(layers):
        if content == details:
            details["shown"] = detail_shown
        temp = out / f"layout-layer-{index}.png"
        render(content, temp, tab)
        source = Image.open(temp)
        if tab:
            source = source.crop((0, 29*SCALE, 800*SCALE, 567*SCALE))
        else:
            source = source.crop((95*SCALE, 30*SCALE, (95+int(content.width))*SCALE, (30+int(content.height))*SCALE))
        r = fp.FrameBounds(bounds_frame)
        if r:
            source = source.resize((round(r.w*SCALE), round(r.h*SCALE)), Image.Resampling.LANCZOS)
            scene.paste(source, (round(r.x*SCALE), round(r.y*SCALE)))
            if bounds_frame == profession:
                draw.text(((r.x+12)*SCALE,(r.y+6)*SCALE), title, font=font(14), fill="#dfba70")
    details["shown"] = detail_shown
    for p in panels:
        b=p.button
        if b and b["shown"]:
            r=fp.FrameBounds(b)
            draw.rectangle((r.x*SCALE,r.y*SCALE,(r.x+r.w)*SCALE,(r.y+r.h)*SCALE),fill="#292b26",outline="#dfba70",width=2)
            draw.text(((r.x+5)*SCALE,(r.y+3)*SCALE),clean(b.text),font=font(11),fill="#dfba70")
    path=out / f"ForeverProfit-{version}-workspace-{width}x{height}.png"
    scene.save(path)
    print(path)

render_workspace(1920,1080)
render_workspace(1366,768)

lua.execute("""
    BagTooltipFixture();FACTS[200]={name='Medium Armor Kit',class=0,sell=200};FP.db.recipes[1001].name='Medium Armor Kit'
    TEST_INV[0][1].stackCount=2;FP.market.quotes[FP.KeyString(key(200))]=nil
    FP.AccountPlanning().quotes[FP.KeyString(key(200))]=nil;GameTooltip:SetBagItem(0,1)
""")
render(lua.globals().GameTooltip, out / f"ForeverProfit-{version}-compact-armor-kit-tooltip.png")

-- Only a restricted child can obtain the selected plan. Ordinary launches
-- mount the browser and never call gameplay or save functions.
local custom=os.getenv("LUTT_CUSTOM_ID")
if custom then
    assert(#custom==64 and custom:match("^%x+$"),"Invalid session")
    require("session").start(custom)
    return
end
local source=debug.getinfo(1,"S").source:gsub("^@",""):gsub("\\","/")
local install=source:match("^(%a:/.*)/[^/]+/[^/]+/[^/]+/[^/]+/[^/]+$")
local watching
local function bridge(action,id)
    assert(action=="list" or action=="show" or action=="trash" or action=="play")
    local command=[[.\lutt-bridge.exe]]
    if install then
        assert(install:lower():match("/win64$") and not install:find('[%%!"^&|<>\r\n]'),"Unsupported install path")
        command='"'..install:gsub("/","\\")..'\\lutt-bridge.exe"'
    end
    command=command.." --disable-ue4ss "..action
    if id then
        assert(#id==64 and id:match("^%x+$"))
        command=command.." "..id
    end
    if install then command='"'..command..'"' end
    local pipe=assert(io.popen(command,"r"))
    local rows,success,err={},false,nil
    for line in pipe:lines() do
        line=line:gsub("\r$","")
        if line:match("^ERROR ") then err=line:sub(7)
        elseif action=="play" and line:match("^RUN %d+$") then
            watching={run=line:sub(5),id=id,ticks=0}
        elseif line=="END" or line=="OK" then success=true
        else
            local key,level,anchor,count,name=line:match("^(%x+) ([%w_]+) (%a+) (%d+) (.+)$")
            if key and #key==64 then
                rows[#rows+1]={key=key,level=level,anchor=anchor,count=count,name=name}
            end
        end
    end
    assert(pipe:close() and success,err or "Map library unavailable")
    table.sort(rows,function(a,b) return a.name==b.name and a.key<b.key or a.name<b.name end)
    return rows
end

local function valid(o) return o and o:IsValid() end
local function color(s,opacity)
    local function c(i) return (tonumber(s:sub(i,i+1),16)/255)^2.2 end
    return {R=c(1),G=c(3),B=c(5),A=opacity or 1}
end
local function path(w) return (w:GetFullName():gsub("^%S+ ","")) end
local function resolve(key)
    if not key then return end
    local w=StaticFindObject(key)
    if valid(w) then return w end
end
local function short(s,n)
    if not utf8 then return s end
    local cut=utf8.offset(s,n+1)
    return cut and s:sub(1,cut-1).."…" or s
end
local navy,blue,mint,gold,cream="152B42","244660","81E2DD","FFD379","FFF7E7"
local host,launcher,layer,active,confirm,dirty
local items,buttons,hidden={}, {}, {}
local selected,notice=1,""
local function refresh()
    confirm=false
    local ok,result=pcall(bridge,"list")
    items=ok and result or {}
    notice=ok and "" or "Cannot read maps. Check the loader installation."
    selected=math.max(1,math.min(selected,#items))
    dirty=true
end
local function close()
    active,confirm,dirty=false,false,false
    local w=resolve(layer)
    if w then w:RemoveFromParent() end
    for k,v in pairs(hidden) do
        local obj=resolve(k)
        if obj and obj:GetVisibility()==2 then obj:SetVisibility(v) end
    end
    hidden,buttons,layer={},{},nil
end
local function mount(menu)
    local tree=menu.WidgetTree
    local root=tree.RootWidget
    local function new(kind) return StaticConstructObject(StaticFindObject("/Script/UMG."..kind),tree) end
    local function slot(canvas,w,x,y,width,height,z)
        local s=canvas:AddChild(w)
        s:SetAnchors({Minimum={X=x,Y=y},Maximum={X=x+width,Y=y+height}})
        s:SetOffsets({Left=0,Top=0,Right=0,Bottom=0})
        s:SetZOrder(z or 1)
    end
    local function box(fill,alpha)
        local w=new("Border")
        w:SetPadding({Left=0,Top=0,Right=0,Bottom=0})
        w:SetBrushColor(color(fill,alpha))
        w:SetVisibility(0)
        return w
    end
    local function label(w,title,size,ink)
        local t=new("TextBlock")
        local font=t.Font
        font.Size=size
        t:SetText(FText(title))
        t:SetColorAndOpacity({SpecifiedColor=color(ink),ColorUseRule=0})
        t:SetJustification(1)
        t:SetVisibility(3)
        local fit=new("ScaleBox")
        fit:SetStretchDirection(1) -- down only
        fit:SetContent(t)
        fit:SetVisibility(3)
        w:SetHorizontalAlignment(2)
        w:SetVerticalAlignment(2)
        w:SetContent(fit)
    end
    if not resolve(launcher) then
        local b=box(gold)
        label(b,"Custom Levels",21,navy)
        local s=root:AddChild(b)
        local anchor={X=1,Y=0}
        s:SetAnchors({Minimum=anchor,Maximum=anchor})
        s:SetAlignment(anchor)
        s:SetSize({X=252,Y=64})
        s:SetPosition({X=-38,Y=36})
        s:SetZOrder(7000)
        launcher=path(b)
    end
    if not active or not dirty then return end
    local old=resolve(layer)
    if old then old:RemoveFromParent() end
    buttons={}
    local shade=box("09192B",.93)
    local canvas=new("CanvasPanel")
    shade:SetContent(canvas)
    slot(root,shade,0,0,1,1,7100)
    layer=path(shade)
    local function tile(x,y,w,h,fill,title,size,ink,click)
        local card=box(fill)
        if title then label(card,title,size,ink) end
        slot(canvas,card,x,y,w,h,title and 2 or 1)
        if click then buttons[#buttons+1]={key=path(card),run=click,fill=fill} end
    end
    tile(.07,.075,.86,.85,navy)
    tile(.07,.075,.86,.009,mint)
    tile(.095,.105,.29,.088,navy,"Custom Levels",36,cream)
    tile(.404,.124,.105,.05,blue,#items..(#items==1 and "  MAP" or "  MAPS"),15,mint)
    tile(.652,.112,.114,.068,blue,"Refresh",18,cream,function()refresh()end)
    tile(.78,.112,.12,.068,cream,"Close",18,navy,close)
    local start=math.floor((selected-1)/5)*5+1
    local function choose(i) watching=nil;selected=i;confirm=false;dirty=true;notice="" end
    for i=start,math.min(start+4,#items) do
        local entry=items[i]
        local fill=i==selected and mint or blue
        tile(.1,.222+(i-start)*.112,.421,.095,fill,short(entry.name,31),21,i==selected and navy or cream,function()choose(i)end)
    end
    local item=items[selected]
    if not item then
        tile(.12,.36,.76,.105,navy,"No custom levels yet",28,cream)
        tile(.12,.465,.76,.08,navy,"Open the editor’s Injector and choose Add to library.",18,mint)
    else
        tile(.544,.222,.355,.543,blue)
        tile(.562,.248,.319,.079,blue,short(item.name,24),24,cream)
        tile(.562,.335,.319,.061,blue,short(item.level,24).."   /   "..item.anchor,16,mint)
        tile(.562,.397,.319,.05,blue,item.count.." changes   •   "..item.key:sub(1,8),14,cream)
        if confirm then
            tile(.562,.485,.319,.069,blue,"Move this map to Trash?",19,gold)
            tile(.567,.588,.145,.091,cream,"Cancel",17,navy,function()choose(selected)end)
            tile(.726,.588,.148,.091,"F69691","Delete map",17,navy,function()
                local ok=pcall(bridge,"trash",item.key)
                refresh()
                notice=ok and "Moved to maps/Trash" or "Delete failed. Check the refreshed list."
            end)
        else
            tile(.567,.472,.307,.08,mint,"Play",21,navy,function()
                local ok,err=pcall(bridge,"play",item.key)
                notice=ok and "Starting isolated session   •   Your level should load automatically" or
                    ("Launch blocked   •   "..short(tostring(err):gsub("^.-:%d+: ",""),98))
                dirty=true
            end)
            tile(.56,.555,.322,.05,blue,"Separate save for this version of the map",14,cream)
            tile(.567,.627,.196,.087,gold,"Show in folder",16,navy,function()
                notice=pcall(bridge,"show",item.key) and "Opened in Explorer" or "File unavailable. Refresh the list."
                dirty=true
            end)
            tile(.775,.627,.099,.087,"F69691","Delete",16,navy,function()confirm=true;dirty=true end)
        end
        if start>1 then tile(.1,.795,.105,.06,blue,"Previous",15,cream,function()choose(start-5)end) end
        tile(.215,.795,.18,.06,navy,"Page "..math.ceil(selected/5).." of "..math.ceil(#items/5),15,mint)
        if start+5<=#items then tile(.416,.795,.105,.06,blue,"Next",15,cream,function()choose(start+5)end) end
    end
    tile(.544,.798,.355,.046,navy,"BadSignal Software",13,mint)
    tile(.1,.863,.8,.042,navy,notice~="" and notice or "Local library   •   Campaign saves are untouched",14,cream)
    dirty=false
end
local messages={
    boot="Map script started   •   Waiting for the game menu…",
    profile="Waiting for the game to load the private profile…",
    streamer="Waiting for the level streaming manager…",
    start="Loading your custom level…",resume="Loading your saved custom level…",
    ready="Playing in a separate window   •   Pause to return here",
    unsupported="This level has no direct playable route in this game build",
    blocked="Custom play stopped   •   Save path or level check failed",
    failed="Could not load the map   •   Check the loader and game version",
    done="Returned from the custom game"
}
local function checkLaunch()
    if not watching then return end
    watching.ticks=watching.ticks+1
    if watching.ticks%10~=0 then return end
    local f=io.open((install or ".").."/maps/Profiles/"..watching.id.."/session.txt","r")
    if f then
        local line=f:read(80) or ""
        f:close()
        local run,state=line:match("^(%d+) (%a+)")
        if run==watching.run and messages[state] and state~=watching.state then
            watching.state=state
            notice=messages[state]
            dirty=true
            if state=="unsupported" or state=="done" or state=="failed" or state=="blocked" then watching=nil;return end
        end
    end
    if not watching.state and watching.ticks==400 then
        notice="No map script response   •   If the new window stays on the menu, close it and update LuttMaps."
        dirty=true
    end
    if watching.state~="ready" and watching.ticks>=1800 then
        watching=nil
        notice="No launch confirmation   •   Check the second window and UE4SS"
        dirty=true
    end
end
local function tick(key)
    local menu
    local all=FindAllOf("W_MainMenu_C") or {}
    for i=#all,1,-1 do
        local w=all[i]
        if valid(w) and not w:GetFName():ToString():match("^Default__") and w:IsVisible() then
            local ok,enabled=pcall(function()return w:IsActivated()end)
            if not ok or enabled~=false then menu=w;break end
        end
    end
    if not menu or host~=path(menu) then
        close()
        local previous=resolve(launcher)
        if previous then previous:RemoveFromParent() end
        launcher=nil
        host=menu and path(menu) or nil
    end
    if not menu then return end
    if active then checkLaunch() end
    if not launcher then mount(menu) end
    if key=="escape" and active then close();return end
    if not active then
        local launch=resolve(launcher)
        if not launch then launcher=nil;return end
        local over=launch:IsHovered()
        launch:SetBrushColor(color(over and cream or gold))
        if not over or key~="click" then return end
        local root=menu.WidgetTree.RootWidget
        for i=0,root:GetChildrenCount()-1 do
            local w=root:GetChildAt(i)
            if w:GetClass():GetFName():ToString()=="UI_LUTT_Button_Generic_C" or path(w)==launcher then
                hidden[path(w)]=w:GetVisibility()
                w:SetVisibility(2)
            end
        end
        active=true;refresh()
    else
        for _,b in ipairs(buttons) do
            local w=resolve(b.key)
            if w then
                local over=w:IsHovered()
                if over and key=="click" then b.run();break end
                if over~=b.over then w:SetRenderOpacity(over and .78 or 1);b.over=over end
            end
        end
    end
    if dirty then mount(menu) end
end
local input,pending,lastError
RegisterKeyBind(Key.LEFT_MOUSE_BUTTON or 1,function() input="click" end)
RegisterKeyBind(Key.ESCAPE or 27,function() input="escape" end)
LoopAsync(100,function()
    if not pending then
        pending=true
        ExecuteInGameThread(function()
            local key=input;input=nil
            local success,err=pcall(tick,key)
            if not success then
                pcall(close)
                if lastError~=err then print("[LuttMaps] "..tostring(err).."\n");lastError=err end
            end
            pending=false
        end)
    end
    return false
end)

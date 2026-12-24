local objects,keys,seq={}, {},0
local cb,hover,mode
local function widget(kind)
    seq=seq+1
    local w={Font={},id="obj"..seq,kind=kind,vis=0,kids={}}
    objects[w.id]=w
    function w:GetFullName()return kind.." "..self.id end
    function w:GetClass()return self end
    function w:GetFName()return self end
    function w:ToString()return kind end
    function w:IsValid()return true end
    function w:IsActivated()return true end
    function w:IsVisible()return self.vis~=2 end
    function w:SetVisibility(v)self.vis=v end
    function w:GetVisibility()return self.vis end
    function w:AddChild(child)table.insert(self.kids,child);return self end
    function w:GetChildrenCount()return #self.kids end
    function w:GetChildAt(i)return self.kids[i+1] end
    function w:SetContent(child)self.child=child end
    function w:SetText(s)self.text=s end
    function w:IsHovered()return self.child and self.child.child and self.child.child.text==hover end
    function w:RemoveFromParent()objects[self.id]=nil end
    return setmetatable(w,{__index=function(_,name)if name:match("^Set")then return function()end end end})
end
local menu=widget("W_MainMenu_C")
menu.WidgetTree={RootWidget=widget("CanvasPanel")}
local native=widget("UI_LUTT_Button_Generic_C")
menu.WidgetTree.RootWidget:AddChild(native)
function StaticFindObject(name)return objects[name] or name:match("^/Script/UMG%.(.+)$")end
function StaticConstructObject(class)return widget(class)end
function FindAllOf(name)assert(name=="W_MainMenu_C");return {menu}end
function FText(s)return s end
Key={}
function RegisterKeyBind(k,f)keys[k]=f end
function LoopAsync(_,f)cb=f end
function ExecuteInGameThread(f)f()end
local removed,opened,played=0,0,nil
io.popen=function(command)
    local rows={}
    if command:match(" list$") then
        for i=1,6-removed do rows[i]=string.rep(tostring(i),64).." Suburb02 World 3 Layout "..i end
        rows[#rows+1]="END"
    else
        if command:match(" play ") then played=command:match(" play (%x+)$")
        elseif command:match(" trash ") then removed=removed+1
        elseif command:match(" show ") then opened=opened+1
        else error(command) end
        if command:match(" play ") then rows[1]="RUN 123" end
        rows[#rows+1]="OK"
    end
    return {lines=function()return function()return table.remove(rows,1) end end,close=function()return true end}
end
dofile("Map Loader/Mods/LuttMaps/Scripts/main.lua")
cb()
local function click(name)hover=name;keys[1]();cb()end
click("Custom Levels");assert(native.vis==2)
io.open=function(file)
    assert(file:match("session.txt$"))
    return {read=function()return "123 ready" end,close=function()end}
end
click("Next");click("Play");for _=1,10 do cb() end;assert(played==string.rep("6",64));click("Show in folder");assert(opened==1)
click("Delete");click("Cancel");assert(removed==0)
click("Delete");click("Delete map");assert(removed==1)
keys[27]();cb();assert(native.vis==0)
print("PASS menu open, page, show, cancel, confirm and restore")

local key=string.rep("a",64)
local dir="D:/Win64/maps/Profiles/"..key
local saved,mode,show,cb,bindings,level,loaded,location
local new,resume,quit,edits,travel=0,0,0,0,0
local valid=function()return true end
local obj={IsValid=valid,IsVisible=valid,IsActivated=valid}
function obj:GetFName()return self end
function obj:ToString()return "menu" end
function obj:GetFullName()return "Widget Pause" end
obj.button_new=obj
obj.button_continue=obj
function obj:NewGamePromptAnswered(ok)assert(ok);new=new+1 end
setmetatable(obj,{__index=function(_,k)
    if k:match("^BndEvt__") then return function()resume=resume+1 end end
end})
local sys={GetProjectSavedDirectory=function()return saved end,QuitGame=function()quit=quit+1 end}
local saves=0
local gi={IsValid=valid,SaveGame=function()saves=saves+1 end,CurrentUserSave={IsValid=valid},FastTravel=function(_,v)travel=travel+1;location=v end}
local helpers={
    GetPlayerController=function()return {IsValid=valid,Pawn=obj}end,
    GetGameInstance=function()gi.CurrentUserSave.CurrentLocation=location;return gi end,
    GetGameplayStatics=function()return {DoesSaveGameExist=valid}end,
    GetKismetSystemLibrary=function()return sys end
}
package.preload.UEHelpers=function()return helpers end
package.preload.runtime=function()return {
    load=function(id)assert(id==key);return level end,
    update=function()edits=edits+1;loaded=true end,loaded=function()return loaded end
}end
os.getenv=function(k)return ({LUTT_CUSTOM_DIR=dir,LUTT_CUSTOM_MODE=mode,LUTT_CUSTOM_ID=key})[k] end
function FindAllOf(class)return show==class and {obj} or {}end
function RegisterKeyBind(code,f)bindings[code]=f end
function LoopAsync(_,f)cb=f end
function ExecuteInGameThread(f)f()end
Key={}
function FName(name)return name end
FText=FName
local button={IsValid=valid,Font={},IsHovered=valid,IsA=valid,GetFullName=function()return "Border Return" end}
button.AddChild=function()return button end
setmetatable(button,{__index=function(_,k)if k:match("^Set")then return valid end end})
obj.WidgetTree={RootWidget=button}
function StaticConstructObject()return button end
function StaticFindObject()return button end
local session=dofile("Map Loader/Mods/LuttMaps/Scripts/session.lua")
local function start(m,s,l)
    mode,saved,level,location,bindings,show,loaded=m,s,l,"TutHome",{},"W_MainMenu_C",false
    session.start(key)
    cb();cb()
end
start("new","C:/MockCampaign/Saved","Tutorial_Home")
assert(quit==1 and new==0 and resume==0 and edits==0)
start("new",dir.."/Saved/","Tutorial_Home")
assert(new==1 and resume==0 and edits==0)
show=nil
for _=1,10 do cb() end
assert(edits>0 and travel==0)
show="Widget_Pause_C";cb();bindings[1]();cb();assert(saves==1 and quit==1);for _=1,8 do cb() end;assert(quit==2)
start("resume",dir.."/Saved","Suburb02")
assert(new==1 and resume==1)
show=nil
for _=1,40 do cb() end
assert(location=="Suburb02" and travel==1 and loaded)
bindings[121]();cb();assert(quit==3 and saves==1)
print("PASS mismatched save path, new, resume, travel, pause Return and F10")

local key=string.rep("a",64)
local dir="D:/Win64/maps/Profiles/"..key
local saved,mode,show,cb,bindings,level,loaded,location
local new,resume,quit,edits,travel=0,0,0,0,0
local timers,cancelled,nested=0,0,false
local fallback=arg and arg[1]=="legacy"
if not fallback then
    function LoopInGameThreadWithDelay(delay,fn)
        assert(delay==150)
        timers=timers+1;cb=fn
        return timers
    end
    function CancelDelayedAction(handle)
        assert(handle==timers)
        cancelled=cancelled+1
        return true
    end
end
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
local saves,pops,row,visited,worldReady=0,0
function obj:RemoveSelfWidgetFromStack()pops=pops+1 end
local skips,scene,playing,cameraOnly,managerAvailable=0,nil,false,false,false
local sequence={IsValid=valid,GetFName=function(self)return self end,ToString=function()return scene end}
local player={IsValid=valid,IsPlaying=function()return playing end,GetSequence=function()return sequence end}
local manager={IsValid=valid,CurrentSequencePlayer=player,SkipCutscene=function()skips=skips+1 end}
function FindFirstOf(name)
    if name=="BP_CinematicManager_C" then return managerAvailable and manager or nil end
    assert(name=="BP_LevelStreamingManager_C")
    return {IsValid=valid,ChangeLevelEvent=function(_,fade,a,b,r)assert(fade and a>=0 and b>=0);travel=travel+1;row=r end}
end

local gi={IsValid=valid,SaveGame=function()saves=saves+1 end,CurrentUserSave={IsValid=valid,MarkHasVisitedLocation=function(_,v)visited=v end},FastTravel=function(_,v)travel=travel+1;location=v end}
local helpers={
    GetPlayerController=function()return {IsValid=valid,Pawn=not cameraOnly and obj or nil}end,
    GetGameInstance=function()gi.CurrentUserSave.CurrentLocation=location;return gi end,
    GetGameplayStatics=function()return {DoesSaveGameExist=valid}end,
    GetKismetSystemLibrary=function()return sys end
}
package.preload.UEHelpers=function()return helpers end
package.preload.runtime=function()return {
    load=function(id)assert(id==key);return level,level=="Current" and "Island" or "World" end,
    update=function()edits=edits+1;loaded=true;if nested then nested=false;cb() end end,loaded=function()return loaded end
}end
os.getenv=function(k)return ({LUTT_CUSTOM_DIR=dir,LUTT_CUSTOM_MODE=mode,LUTT_CUSTOM_ID=key})[k] end
function FindAllOf(class)return show==class and {obj} or {}end
function RegisterKeyBind(code,f)bindings[code]=f end
local pending
function LoopAsync(_,f)assert(fallback);cb=f end
function ExecuteInGameThread(f)
    assert(fallback)
    if pending then assert(pending==true);pending=f else f() end
end
Key={}
function FName(name)return name end
FText=FName
local button={IsValid=valid,Font={},IsHovered=valid,IsA=valid,GetFullName=function()return "Border Return" end}
button.AddChild=function()return button end
setmetatable(button,{__index=function(_,k)if k:match("^Set")then return valid end end})
obj.WidgetTree={RootWidget=button}
function StaticConstructObject()return button end
function StaticFindObject(name)if name:match("PersistentLevel$") and not worldReady then return nil end;return button end
local session=dofile("Map Loader/Mods/LuttMaps/Scripts/session.lua")
local function start(m,s,l)
    mode,saved,level,location,bindings,show,loaded=m,s,l,"TutHome",{},"W_MainMenu_C",false
    worldReady=false;row=nil;visited=nil
    session.start(key)
    cb();cb()
end
start("new","C:/MockCampaign/Saved","Tutorial_Home")
assert(quit==1 and new==0 and resume==0 and edits==0)
start("new",dir.."/Saved/","Tutorial_Home")
assert(new==0 and resume==0 and edits==0 and pops==1 and travel==1)
assert(row=="TutHome_Default" and visited=="TutHome")
show=nil; cameraOnly=true;managerAvailable=true
scene="LS_01a_ArrivingHome";playing=true;cb()
scene="LS_01b_BarnScene";playing=false;cb()
assert(skips==0)
playing=true;cb();cb();assert(skips==1 and not loaded)
cameraOnly=false;for _=1,12 do cb() end
assert(not loaded and travel==1)
worldReady=true
show=nil
for _=1,10 do cb() end
assert(edits>0 and travel==1)
show="Widget_Pause_C";cb();bindings[1]();cb();assert(saves==1 and quit==1);for _=1,8 do cb() end;assert(quit==2)
start("resume",dir.."/Saved","Suburb02")
assert(new==0 and resume==0 and pops==2 and row=="Suburb02_Default" and visited=="Suburb02")
worldReady=true
show=nil
for _=1,40 do cb() end
assert(travel==2 and loaded and skips==1)
bindings[121]();cb();assert(quit==3 and saves==1)
start("resume",dir.."/Saved","Tutorial_Home")
assert(row=="TutHome_Default" and visited=="TutHome" and travel==3)
player.Sequence=sequence;cb();cb();assert(skips==2)
playing=false
start("new",dir.."/Saved","Current")
assert(row=="Suburb02_Default" and visited=="Suburb02" and travel==4)
show=nil;worldReady=true;for _=1,610 do cb() end;assert(loaded)
playing=true;cb();assert(skips==2)
local old=edits
nested=true;cb();assert(edits==old+1)
if fallback then
    pending=true
    for _=1,30 do cb() end
    local fn=pending;pending=nil;fn()
    assert(edits==old+2)
else
    assert(timers==5 and cancelled==3)
end
old=edits
for _=1,10000 do cb() end
assert(edits==old+10000)
bindings[121]();cb()
assert(quit==4 and saves==1)
for _=1,100 do cb() end
assert(edits==old+10000 and quit==4)
if not fallback then assert(cancelled==4) end
start("new",dir.."/Saved","MainMenu")
assert(new==0 and resume==0 and travel==4 and not loaded and quit==5)
print("PASS "..(fallback and "legacy" or "game-thread").." single timer, re-entry, 10000 ticks and shutdown")
print("PASS direct travel, targeted barn skip on fresh and resumed home only, unrelated scenes, Return and F10")

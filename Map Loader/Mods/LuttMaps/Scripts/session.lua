-- Runs only in the separate game. Never replace, copy or remove save files.
local helpers=require("UEHelpers")
local runtime=require("runtime")
-- Direct, non-cinematic rows from LUTT's DT_LevelLoadConfigs. The location
-- stored in Save_User is a different name from the level and streaming row.
local routes={
    Tutorial_Home={"TutHome","TutHome_Default"},
    Suburb01Edit={"Suburb01","Suburb01_Default"},
    PublicBuildings0fix={"Public","PublicBuildings01_Default"},
    Apartment01={"Apartment","Apartment_Default"},
    Downtown01B={"Downtown","Downtown_Default"},
    Hospital_RadioStation={"HospitalRadio","HospitalRadio_Default"},
    Library={"LibraryPostOffice","LibraryPostOffice_Default"},
    MarketTEST={"Market","Market_Default"},
    MarketPOSTGAME={"Market","Market_PostGame"},
    Midtown01={"Midtown","Midtown_Default"},
    Park={"Park01","Park01_Default"}, Park03={"Park03","Park03_Default"},
    School={"School","School_Default"}, Tower={"Tower","Tower_Default"},
    Suburb04B={"Suburb04","Suburb04_Default"},
    TrainStation={"TrainStation","TrainStation_Default"}
}
for _,id in ipairs({"Suburb02","Suburb03","Suburb05","Suburb06"}) do
    routes[id]={id,id.."_Default"}
end
routes.Tutorial_Home_Cave=routes.Tutorial_Home
routes.Current=routes.Tutorial_Home
local function valid(o)return o and o:IsValid()end
local function visible(class)
    local all=FindAllOf(class) or {}
    for i=#all,1,-1 do
        local w=all[i]
        if valid(w) and not w:GetFName():ToString():match("^Default__") and w:IsVisible() then
            local ok,active=pcall(function()return w:IsActivated()end)
            if not ok or active~=false then return w end
        end
    end
end
local function normalize(p)
    return p:gsub("\\","/"):gsub("/+$",""):lower()
end
local function assertProfile(id)
    local expected=normalize(assert(os.getenv("LUTT_CUSTOM_DIR")))
    assert(expected:sub(-#id-15)=="/maps/profiles/"..id,"Invalid custom folder")
    local saved=helpers.GetKismetSystemLibrary():GetProjectSavedDirectory()
    local actual=normalize(type(saved)=="string" and saved or saved:ToString())
    assert(actual==expected.."/saved","Unreal did not select the private save directory")
end
-- The home level starts the barn conversation independently of the title
-- cinematic. Let LUTT finish its own camera, audio and input cleanup.
local function skipBarnIntro()
    local manager=FindFirstOf("BP_CinematicManager_C")
    if not valid(manager) then return false end
    local player=manager.CurrentSequencePlayer
    if not valid(player) or not player:IsPlaying() then return false end
    local sequence=player.Sequence
    if not valid(sequence) then sequence=player:GetSequence() end
    if not valid(sequence) or sequence:GetFName():ToString()~="LS_01b_BarnScene" then return false end
    manager:SkipCutscene()
    return true
end
local function button(pause)
    local tree=pause.WidgetTree
    local root=tree.RootWidget
    local function new(kind)return StaticConstructObject(StaticFindObject("/Script/UMG."..kind),tree)end
    local b,t=new("Border"),new("TextBlock")
    t:SetText(FText("Return to Menu"))
    local font=t.Font
    font.Size=20
    t:SetVisibility(3)
    t:SetColorAndOpacity({SpecifiedColor={R=.01,G=.025,B=.055,A=1},ColorUseRule=0})
    b:SetPadding({Left=22,Top=14,Right=22,Bottom=14})
    b:SetContent(t)
    b:SetVisibility(0)
    local slot=root:AddChild(b)
    if root:IsA(StaticFindObject("/Script/UMG.CanvasPanel")) then
        local a={X=1,Y=0}
        slot:SetAnchors({Minimum=a,Maximum=a})
        slot:SetAutoSize(true)
        slot:SetAlignment(a)
        slot:SetPosition({X=-38,Y=36})
        slot:SetZOrder(7200)
    else
        slot:SetHorizontalAlignment(3)
        slot:SetVerticalAlignment(1)
        slot:SetPadding({Left=0,Top=36,Right=38,Bottom=0})
    end
    return b
end
local function start(id)
    -- The DLL plan is available only after the bridge validates the inherited
    -- low-integrity token and independently reconstructs this exact profile.
    local level,anchor=runtime.load(id)
    -- Islands need a host without the tutorial's delayed cinematic and pawn reset.
    local island=level=="Current" and anchor=="Island"
    local route=island and routes.Suburb02 or routes[level]
    local required=island and "Suburb02" or (level=="Current" and "Tutorial_Home" or level)
    local run=os.getenv("LUTT_CUSTOM_RUN")
    local last
    local function report(state)
        if state==last or not run then return end
        local f=io.open(os.getenv("LUTT_CUSTOM_DIR").."/session.txt","w")
        if f then f:write(run.." "..state);f:close();last=state end
    end
    report("boot")
    local click,leave,closed,started,entered
    local timer,updating
    local host,back
    local ticks,ready=0,0
    local saving
    local barnTicks=route==routes.Tutorial_Home and 600 or 0
    local function quit()
        local pc=helpers.GetPlayerController()
        if not valid(pc) then leave=true;return end
        local system=helpers.GetKismetSystemLibrary()
        closed=true
        if timer and type(CancelDelayedAction)=="function" then
            pcall(CancelDelayedAction,timer)
            timer=nil
        end
        if last~="failed" and last~="blocked" and last~="unsupported" then report("done") end
        system:QuitGame(pc,pc,0,false)
    end
    local function tick(clicked)
        if leave then quit();return end
        if saving then
            saving=saving-1
            if saving<=0 then quit() end
            return
        end
        ticks=ticks+1
        assert(runtime.loaded() or ticks<1200,"Level did not load in time")
        local menu=visible("W_MainMenu_C")
        if not started then
            if not menu then return end
            assertProfile(id)
            if not route then report("unsupported");error("No direct playable route for "..level) end
            local gi=helpers.GetGameInstance()
            local streamer=FindFirstOf("BP_LevelStreamingManager_C")
            if not valid(gi) or not valid(gi.CurrentUserSave) then report("profile");return end
            if not valid(streamer) then report("streamer");return end
            local mode=os.getenv("LUTT_CUSTOM_MODE")
            assert(mode=="new" or mode=="resume","Missing profile mode")
            if mode=="resume" then
                assert(helpers.GetGameplayStatics():DoesSaveGameExist("MasterSaveData",0),"Cannot resume this profile")
            end
            -- LUTT already initializes CurrentUserSave at the title screen.
            -- Don't invoke the story menu handlers, even on resume. They can
            -- start the opening sequence or redirect to the last street.
            local user=gi.CurrentUserSave
            user:MarkHasVisitedLocation(route[1])
            user.CurrentLocation=route[1]
            menu:RemoveSelfWidgetFromStack()
            started=true
            report(mode=="resume" and "resume" or "start")
            streamer:ChangeLevelEvent(true,0.1,0.2,FName(route[2]))
            return
        end
        if menu and entered then quit();return end
        -- A cinematic can own the camera before a playable pawn exists.
        -- Check only during initial travel in the verified custom process.
        if barnTicks>0 then
            barnTicks=barnTicks-1
            local ok,skipped=pcall(skipBarnIntro)
            if not ok then
                print("[LuttMaps] Barn skip unavailable: "..tostring(skipped).."\n")
            elseif skipped then
                print("[LuttMaps] Requested skip of LS_01b_BarnScene\n")
            end
            if not ok or skipped then barnTicks=0 end
        end
        if menu then return end
        local pause=visible("Widget_Pause_C")
        if pause then
            local name=pause:GetFullName()
            local b=host==name and back and StaticFindObject(back)
            if not valid(b) then
                b=button(pause)
                host,back=name,b:GetFullName():gsub("^%S+ ","")
            end
            local over=b:IsHovered()
            b:SetBrushColor(over and {R=1,G=.93,B=.8,A=1} or {R=.22,G=.76,B=.72,A=1})
            if clicked and over then
                if not runtime.loaded() then quit();return end
                assertProfile(id)
                local gi=helpers.GetGameInstance()
                assert(valid(gi) and valid(gi.CurrentUserSave),"No custom user loaded")
                -- Saving the temporary raised island position would offset
                -- the next spawn by a further 15,000 cm on each resume.
                if anchor=="Island" then gi:SaveCurrentUserData() else gi:SaveGame() end
                saving=8
            end
            return
        end
        local pc=helpers.GetPlayerController()
        if not valid(pc) or not valid(pc.Pawn) then return end
        local gi=helpers.GetGameInstance()
        if not valid(gi) or not valid(gi.CurrentUserSave) then return end
        local path="/Game/Levels/"..required.."."..required..":PersistentLevel"
        if not valid(StaticFindObject(path)) then ready=0;return end
        entered=true
        ready=ready+1
        if ready<(island and 15 or 3) then return end
        assertProfile(id)
        runtime.update()
        if runtime.loaded() then report("ready") end
    end
    RegisterKeyBind(Key.LEFT_MOUSE_BUTTON or 1,function()click=true end)
    RegisterKeyBind(Key.F10 or 121,function()leave=true end)
    -- All world access, including post-load fall recovery, shares one timer.
    -- Never schedule another action from a tick or run a second movement loop.
    local function update()
        if closed or updating then return end
        updating=true
        local pressed=click
        click=false
        local ok,err=pcall(tick,pressed)
        updating=false
        if not ok then
            leave=true
            print("[LuttMaps] Custom session stopped: "..tostring(err).."\n")
            if last~="unsupported" then pcall(report,started and "failed" or "blocked") end
        end
    end
    if type(LoopInGameThreadWithDelay)=="function" then
        timer=LoopInGameThreadWithDelay(150,update)
        return
    end

    -- Older UE4SS releases only have the asynchronous scheduler. Reuse the
    -- callback and keep at most one request in flight, even during long loads.
    local queued=false
    local function dispatch()
        update()
        queued=false
    end
    LoopAsync(150,function()
        if closed then return true end
        if not queued then
            queued=true
            ExecuteInGameThread(dispatch)
        end
        return false
    end)
end
return {start=start}

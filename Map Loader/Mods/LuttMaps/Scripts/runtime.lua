local helpers = require("UEHelpers")
local function log(s) print("[LuttMaps] "..tostring(s).."\n") end
local function valid(obj) return obj and obj:IsValid() end
local function tokens(line)
    local result={}
    for token in line:gmatch("%S+") do result[#result+1]=token end
    return result
end
local surfaces={
    Grass="/Game/stylized_house/Materials/building_materials/base_materials/MI_grass_NoSnow.MI_grass_NoSnow",
    Road="/Game/Materials/Street/M_Asphalt_NoSnow.M_Asphalt_NoSnow",
    Snow="/Game/ChristmasMarket/Materials/MI_Snow_Master.MI_Snow_Master"
}
surfaces.Dirt=surfaces.Grass
local materials={}
local function decode(pipe)
    local line=assert(pipe:read("*l"),"No reply from lutt-bridge.exe")
    local spawn
    local prefix,x,y,z=line:match("^(OK2 .+) START (%-?%d+) (%-?%d+) (%-?%d+)%s*$")
    if prefix then line=prefix;spawn={X=tonumber(x),Y=tonumber(y),Z=tonumber(z)} end
    local preset,anchor,level,count=line:match("^OK2 ([%w_]+) (%a+) ([%w_]+) (%d+)%s*$")
    assert(count and tonumber(count)<=8192,line)
    local lights=tokens(assert(pipe:read("*l")))
    local sky
    if lights[1]=="SKY" then
        assert(#lights==12,"Invalid lighting")
        sky={}
        for j=2,12 do sky[j-1]=assert(tonumber(lights[j])) end
    else assert(lights[1]=="DEFAULT","Bad environment") end
    local rows={}
    for i=1,tonumber(count) do
        local row=tokens(assert(pipe:read("*l"),"Truncated edit list"))
        assert((#row==15 or (#row==16 and surfaces[row[16]] and row[1]=="spawn" and
            row[2]=="mesh" and row[4]=="/Engine/BasicShapes/Cube.Cube")) and row[4]:match("^/[%w_/%.-]+$"),"Invalid edit")
        local a={action=row[1],kind=row[2],target=row[3],asset=row[4],surface=row[16]}
        for j=5,15 do a[j-4]=assert(tonumber(row[j])) end
        rows[i]=a
    end
    assert(not pipe:read("*l"),"Trailing data")
    return {preset=preset,anchor=anchor,level=level,sky=sky,rows=rows,spawn=spawn}
end
local function readMap(id)
    assert(#id==64 and id:match("^%x+$"))
    local source=debug.getinfo(1,"S").source:gsub("^@",""):gsub("\\","/")
    local root=source:match("^(%a:/.*)/[^/]+/[^/]+/[^/]+/[^/]+/[^/]+$")
    local command=[[.\lutt-bridge.exe]]
    if root then
        assert(root:lower():match("/win64$") and not root:find('[%%!"^&|<>\r\n]'),"Unsupported install path")
        command='"'..root:gsub("/","\\")..'\\lutt-bridge.exe"'
    end
    command=command.." --disable-ue4ss plan "..id
    if root then command='"'..command..'"' end
    local pipe=assert(io.popen(command,"r"))
    local ok,plan=pcall(decode,pipe)
    local closed=pipe:close()
    assert(ok,plan)
    assert(closed,"Map reader failed")
    return plan
end
local plan
local function attempt(fn,...)
    local done,err=pcall(fn,...)
    if not done then log(err) end
    return done
end
local function color(data,index)
    local function linear(n) n=n/255;return n<=0.04045 and n/12.92 or ((n+0.055)/1.055)^2.4 end
    return {R=linear(data[index]),G=linear(data[index+1]),B=linear(data[index+2]),A=1}
end
local function environment()
    local data=plan.sky
    if data then
        attempt(function()
            local sky=FindFirstOf("BP_Sky_Sphere_C")
            if not valid(sky) then return end
            local mat=sky["Sky material"]
            if valid(mat) then
                mat:SetVectorParameterValue(FName("Zenith Color"),color(data,1))
                mat:SetVectorParameterValue(FName("Horizon color"),color(data,4))
            end
        end)
        attempt(function()
            local light=FindFirstOf("SkyLightComponent")
            if valid(light) then light:SetIntensity(data[11]/1000) end
        end)
    end
    if not data and plan.preset=="Original" then return end
    local fog=FindFirstOf("ExponentialHeightFogComponent")
    if not valid(fog) then return end
    if data then
        fog:SetFogDensity(data[10]/10000)
        fog:SetFogInscatteringColor(color(data,7))
    elseif plan.preset=="Twilight" then
        fog:SetFogDensity(0.018)
        fog:SetFogInscatteringColor({R=0.22,G=0.19,B=0.42,A=1})
    elseif plan.preset=="Mist" then
        fog:SetFogDensity(0.065)
        fog:SetFogInscatteringColor({R=0.65,G=0.78,B=0.90,A=1})
    end
end
local function resolve(path)
    local obj=StaticFindObject(path)
    if not valid(obj) then LoadAsset(path);obj=StaticFindObject(path) end
    assert(valid(obj),"Unavailable asset "..path)
    return obj
end
local function makeMesh(world,path,p,r)
    local mesh=resolve(path)
    assert(mesh:IsA("/Script/Engine.StaticMesh"),"Expected StaticMesh")
    local actor=world:SpawnActor(resolve("/Script/Engine.StaticMeshActor"),p,r)
    assert(valid(actor),"Mesh actor spawn failed")
    local comp=actor.StaticMeshComponent
    assert(valid(comp),"Missing mesh component")
    comp:SetMobility(2)
    assert(comp:SetStaticMesh(mesh)~=false,"SetStaticMesh failed")
    return actor
end
local function paint(comp,name)
    local mat=materials[name]
    if not valid(mat) then
        mat=resolve(surfaces[name])
        if name=="Dirt" then
            local tex="/Game/AdvancedFurShader/Textures/Dirt/"
            local dirt=comp:CreateDynamicMaterialInstance(0,mat,FName("None"))
            assert(valid(dirt),"Missing ground material instance")
            dirt:SetTextureParameterValue(FName("BaseColor"),resolve(tex.."dirt_01_diffuse.dirt_01_diffuse"))
            dirt:SetTextureParameterValue(FName("Normal"),resolve(tex.."dirt_01_normal.dirt_01_normal"))
            mat=dirt
        end
        materials[name]=mat
    end
    comp:SetMaterial(0,mat)
end
local function original(level,a)
    local obj=StaticFindObject(level.."."..a.target)
    assert(valid(obj),"Missing original "..a.target)
    local expected=a.kind=="mesh" and "/Script/Engine.StaticMeshActor" or a.asset
    assert(obj:IsA(expected),"Wrong class for "..a.target)
    if a.kind=="mesh" then
        local mesh=obj.StaticMeshComponent.StaticMesh
        assert(valid(mesh) and mesh:GetFullName():match(" (%S+)$")==a.asset,"Mesh changed on "..a.target)
    end
    return obj
end
local function apply(world,level,base,a)
    local p={X=base.X+a[1],Y=base.Y+a[2],Z=base.Z+a[3]}
    local r={Pitch=a[4],Yaw=a[5],Roll=a[6]}
    local actor
    if a.action=="spawn" then
        if a.kind=="mesh" then actor=makeMesh(world,a.asset,p,r)
        else
            local cls=resolve(a.asset)
            assert(cls:IsA("/Script/Engine.BlueprintGeneratedClass"),"Expected Blueprint class")
            actor=world:SpawnActor(cls,p,r)
        end
        assert(valid(actor),"Spawn failed "..a.asset)
    else
        actor=original(level,a)
        if a.action=="remove" then
            -- Keep references held by quest scripts valid for this session.
            actor:SetActorEnableCollision(false)
            actor:SetActorHiddenInGame(true)
            return
        end
        if valid(actor.RootComponent) then actor.RootComponent:SetMobility(2) end
        assert(actor:K2_SetActorLocationAndRotation(p,r,false,{},true)~=false,"Could not move "..a.target)
    end
    actor:SetActorScale3D({X=a[7],Y=a[8],Z=a[9]})
    actor:SetActorEnableCollision(a[10]==1)
    actor:SetActorHiddenInGame(a[11]==1)
    if a.surface then paint(actor.StaticMeshComponent,a.surface) end
end
local function findLevel(world)
    if plan.level=="Current" then return "" end
    local path="/Game/Levels/"..plan.level.."."..plan.level..":PersistentLevel"
    local found=StaticFindObject(path)
    if valid(found) then
        local ok,owner=pcall(function()return found:GetWorld()end)
        if ok and valid(owner) and owner:GetAddress()~=world:GetAddress() then return end
        return path
    end
    return nil
end
local lastWorld,base,nextEdit,level,failed,landable
local respawn,lowest,retry
local function placeBean(pawn,dest)
    if pawn:K2_TeleportTo(dest,pawn:K2_GetActorRotation())==false then return false end
    if valid(pawn.CharacterMovement) then pawn.CharacterMovement:StopMovementImmediately() end
    return true
end
local function supportsStart(a,start)
    if a.asset~="/Engine/BasicShapes/Cube.Cube" or a.action=="remove" or a[10]~=1 or a[11]~=0 then return false end
    local half=50*math.abs(a[9])
    if a.surface then
        -- Tangent tiles are rotated about their top centre. Compare that point
        -- to the editor's selected sample, not to the cube's displaced pivot.
        local p,r=math.rad(a[4]),math.rad(a[6])
        return math.abs(a[1]-half*math.sin(p)*math.cos(r)-start.X)<1 and
            math.abs(a[2]+half*math.sin(r)-start.Y)<1 and
            math.abs(a[3]+half*math.cos(p)*math.cos(r)-start.Z)<1
    end
    local dx,dy,yaw=start.X-a[1],start.Y-a[2],math.rad(a[5])
    return a[4]==0 and a[6]==0 and math.abs(a[3]+half-start.Z)<=1 and
        math.abs(dx*math.cos(yaw)+dy*math.sin(yaw))+55<50*math.abs(a[7]) and
        math.abs(dy*math.cos(yaw)-dx*math.sin(yaw))+55<50*math.abs(a[8])
end
local function tick()
    local controller=helpers.GetPlayerController()
    if not valid(controller) or not valid(controller.Pawn) then return end
    local pawn=controller.Pawn
    local world=controller:GetWorld()
    if not valid(world) then return end
    local id=world:GetAddress()
    if id~=lastWorld then
        level=findLevel(world)
        if not level then return end
        base={X=0,Y=0,Z=0}
        if plan.anchor~="World" then
            local p=pawn:K2_GetActorLocation()
            base={X=p.X,Y=p.Y,Z=p.Z}
            if plan.anchor=="Island" then base.Z=base.Z+15000
            elseif valid(pawn.CapsuleComponent) then base.Z=base.Z-pawn.CapsuleComponent:GetScaledCapsuleHalfHeight() end
        end
        materials={}
        respawn,lowest,retry=nil,math.huge,0
        lastWorld,nextEdit,failed,landable=id,1,0,false
        attempt(environment)
    end
    if nextEdit>#plan.rows then
        -- Keep island recovery separate from named levels, whose original
        -- terrain can legitimately extend below the custom edits.
        if respawn and retry>0 then retry=retry-1
        elseif respawn and pawn:K2_GetActorLocation().Z < base.Z+lowest-250 then
            retry=12
            if placeBean(pawn,respawn) then log("Returned Bean to the island after a fall") end
        end
        return
    end
    local start=plan.spawn or {X=0,Y=0,Z=0}
    for i=nextEdit,math.min(nextEdit+15,#plan.rows) do
        local a=plan.rows[i]
        nextEdit=i+1
        if not attempt(apply,world,level,base,a) then failed=failed+1
        elseif a.asset=="/Engine/BasicShapes/Cube.Cube" and a.action~="remove" and a[10]==1 and a[11]==0 then
            lowest=math.min(lowest,a[3]-50*math.abs(a[9]))
            if supportsStart(a,start) then landable=true end
        end
    end
    if nextEdit>#plan.rows then
        -- Components now own the materials. Don't hold Lua wrappers through
        -- streaming, garbage collection or a subsequent world change.
        materials={}
        log("Applied "..(#plan.rows-failed).." changes. Failed: "..failed)
        if plan.anchor=="Island" or plan.spawn then
            if (landable or plan.anchor~="Island") and failed==0 then
                local h=valid(pawn.CapsuleComponent) and pawn.CapsuleComponent:GetScaledCapsuleHalfHeight() or 100
                local dest={X=base.X+start.X,Y=base.Y+start.Y,Z=base.Z+start.Z+h+10}
                if not placeBean(pawn,dest) then log("Bean start blocked")
                else
                    if plan.anchor=="Island" then respawn=dest end
                    log(("Bean start %.0f %.0f %.0f"):format(start.X,start.Y,start.Z))
                end
            else log("No safe island start, keeping the player in place") end
        end
    end
end
return {
    load=function(id)
        plan=readMap(id)
        lastWorld,respawn=nil,nil
        materials={}
        log("Loaded "..#plan.rows.." changes for "..plan.level)
        return plan.level,plan.anchor
    end,
    update=tick,
    loaded=function() return lastWorld~=nil and nextEdit>#plan.rows end
}

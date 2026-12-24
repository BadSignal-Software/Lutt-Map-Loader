-- Run from the loader repo root with Lua 5.4 or fengari-node-cli.
local valid=function() return true end
local model="/Game/Meshes/Rock.Rock"
local target="/Game/Levels/Suburb02.Suburb02:PersistentLevel"
local function make()
    local comp={IsValid=valid,SetMobility=function(self,v)self.mobility=v end,SetStaticMesh=function(self,m)self.mesh=m;return true end}
    function comp:SetMaterial(slot,m) assert(slot==0);self.material=m end
    function comp:CreateDynamicMaterialInstance(slot,base,name)
        return {IsValid=valid,base=base,SetTextureParameterValue=function(self,k,v) self[k]=v.name end}
    end
    comp.StaticMesh={IsValid=valid,GetFullName=function()return "StaticMesh "..model end}
    local a={RootComponent=comp,StaticMeshComponent=comp,IsValid=valid,IsA=valid}
    function a:K2_SetActorLocationAndRotation(p,r) self.p=p;self.r=r;return true end
    function a:SetActorEnableCollision(v) self.collision=v end
    function a:SetActorHiddenInGame(v) self.hidden=v end
    function a:SetActorScale3D(v) self.scale=v end
    return a
end
local rock,npc=make(),make()
local worldId,loaded,ready=1,false,false
local world={IsValid=valid,GetAddress=function()return worldId end}
local calls={}
function world:SpawnActor(cls,p,r)
    local actor=make();actor.p=p;actor.r=r;actor.cls=cls;calls[#calls+1]=actor;return actor
end
local pawn={IsValid=valid,K2_GetActorLocation=function()return {X=2,Y=3,Z=4}end,
  K2_GetActorRotation=function()return {}end,K2_TeleportTo=function(self,p)self.landed=p;return true end}
local controller={IsValid=valid,Pawn=pawn,GetWorld=function()return world end}
package.preload.UEHelpers=function()return {GetPlayerController=function()if ready then return controller end end}end
local queue,rows,density
function LoopAsync(ms,cb)queue=cb end
function ExecuteInGameThread(cb)cb()end
function FindFirstOf(k)
    if k=="ExponentialHeightFogComponent" then return {IsValid=valid,SetFogDensity=function(_,v)density=v end,SetFogInscatteringColor=valid} end
end
function StaticFindObject(name)
    if name==target then return loaded and {IsValid=valid} or nil end
    if name==target..".StaticMeshActor_1" then return rock end
    if name==target..".Character_Holly_C_1" then return npc end
    return {name=name,IsValid=valid,IsA=valid}
end
io.popen=function()return {read=function()return table.remove(rows,1)end,close=valid}end
local runtime=dofile("Map Loader/Mods/LuttMaps/Scripts/runtime.lua")
local function load()
    runtime.load(string.rep("a",64))
    queue=runtime.update
end
rows={"ERROR Checksum mismatch"};assert(not pcall(load) and not queue)
rows={"OK2 Lighting_Suburb02Evening World Suburb02 19","SKY 120 94 23 44 123 88 100 102 222 400 600",
  "edit mesh StaticMeshActor_1 "..model.." 100 200 300 5 90 15 1 1.5 2 1 0",
  "remove actor Character_Holly_C_1 /Game/AI/Character_Holly.Character_Holly_C 0 0 0 0 0 0 1 1 1 0 1"}
for _=1,17 do rows[#rows+1]="spawn actor - /Game/AI/Character_Paul.Character_Paul_C 1 2 3 0 0 0 1 1 1 0 0" end
load();queue();assert(#calls==0);ready=true;queue();assert(#calls==0);loaded=true;queue()
assert(#calls==14 and density==.04 and rock.p.X==100 and rock.scale.Y==1.5 and rock.r.Yaw==90)
assert(npc.hidden and not npc.collision)
queue();queue();assert(#calls==17)
worldId=2;queue();assert(#calls==31)
rows={"OK2 Original Island Current 1","DEFAULT","spawn mesh - /Engine/BasicShapes/Cube.Cube 0 0 -50 0 0 0 20 20 1 1 0"}
load();queue();assert(#calls==32 and calls[32].StaticMeshComponent.mesh and pawn.landed.Z==15114)
pawn.landed=nil
rows={"OK2 Original Island Current 1","DEFAULT","spawn mesh - /Engine/BasicShapes/Cube.Cube 0 0 -50 0 0 0 20 20 1 0 0"}
load();queue();assert(not pawn.landed)
function FName(name)return name end
local tile="spawn mesh - /Engine/BasicShapes/Cube.Cube 0 0 -160 0 0 0 4 4 3.2 1 0 "
rows={"OK2 Original Island Current 1","DEFAULT",tile.."Other"}
assert(not pcall(load))
rows={"OK2 Original Island Current 4","DEFAULT",tile.."Dirt",tile.."Snow",tile.."Grass",tile.."Road"}
load();queue()
assert(pawn.landed and calls[#calls-3].StaticMeshComponent.material.BaseColor:find("dirt_01_diffuse"))
assert(calls[#calls-2].StaticMeshComponent.material.name:find("MI_Snow_Master"))
assert(calls[#calls-1].StaticMeshComponent.material.name:find("MI_grass_NoSnow"))
assert(calls[#calls].StaticMeshComponent.material.name:find("M_Asphalt_NoSnow"))
local selected="spawn mesh - /Engine/BasicShapes/Cube.Cube 800 -400 -160 0 0 0 4 4 3.2 1 0 Road"
rows={"OK2 Original Island Current 1 START 800 -400 0","DEFAULT",selected}
load();queue();assert(pawn.landed.X==802 and pawn.landed.Y==-397 and pawn.landed.Z==15114)
pawn.landed=nil
queue();assert(pawn.landed and pawn.landed.X==802)
pawn.landed=nil
rows={"OK2 Original Island Current 1 START 0 0 0","DEFAULT",selected}
load();queue();assert(not pawn.landed)
print("PASS selected spawn, recovery and unsupported start")
print("PASS landscape, dirt, grass, snow, road and landing")
print("PASS level gating, edits, removal, fog, batching, spawning, world travel and island floor check")

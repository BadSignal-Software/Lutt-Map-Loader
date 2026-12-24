import {spawnSync} from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
const root=fs.mkdtempSync('target/loader-')
fs.mkdirSync(path.join(root,'maps'))
for(const file of ['lutt_loader.dll','lutt-bridge.exe'])fs.copyFileSync('target/release/'+file,path.join(root,file))
function check(bytes,expected,status=1){
 fs.writeFileSync(path.join(root,'maps/active.luttmap'),bytes)
 const proc=spawnSync(path.resolve(root,'lutt-bridge.exe'),[],{encoding:'utf8',windowsHide:true})
 assert.equal(proc.status,status,proc.stdout||proc.stderr)
 assert.match(proc.stdout,expected)
 if(status)assert(!/^spawn /m.test(proc.stdout))
}
function file(data){
 const body=Buffer.from(JSON.stringify(data))
 const header=Buffer.alloc(16)
 header.write('LUTTMAP\0');header.writeUInt32LE(2,8);header.writeUInt32LE(body.length,12)
 const msg=Buffer.concat([header,body])
 return Buffer.concat([msg,createHash('sha256').update(msg).digest()])
}
const project={meta:{name:'Loader test'},environment:{level:'Suburb02',anchor:'World',preset:'Original'},actors:[
 {asset:'/Game/Meshes/Rock.Rock',pos:[10,0,5],rot:[0,90,0],scale:[1,1,1],properties:{hidden:false,collision:true},target:'StaticMeshActor_1',remove:false}
]}
const bytes=file(project)
check(bytes,/edit mesh StaticMeshActor_1/,0)
for(const [offset,reason] of [[0,/magic/],[8,/version/],[12,/length/],[18,/Checksum/],[bytes.length-1,/Checksum/]]){
 const b=Buffer.from(bytes);b[offset]^=1;check(b,reason)
}
check(bytes.subarray(0,8),/size/)
project.actors[0].target='WorldSettings_1'
check(file(project),/target/)
if(process.argv[2])check(fs.readFileSync(process.argv[2]),/OK2 /,0)
console.log("PASS DLL and host")

const landscape={origin:[0,0,0],size:400,heights:Array(625).fill(0),snow:Array(625).fill(false),paint:Array(625).fill('Grass')}
const island={...project,environment:{level:'Current',anchor:'Island',preset:'Original'},actors:[],landscape}
landscape.heights[3]=100
landscape.snow[1]=true
landscape.paint[1]='Road'
landscape.paint[5]='Dirt'
check(file(island),/^OK2 Original Island Current 625\s+DEFAULT\s+.* Grass\s+.* Snow\s+.* 7\.12502 0 .* Grass\s+.* Grass\s+.* Grass\s+.* Dirt/,0)
for(const invalid of [{size:0},{origin:[1,0,0]},{paint:['Dirt']},{snow:[]},{heights:Array(625).fill(1)},{paint:Array(625).fill('/Game/Bad')}]){
 check(file({...island,landscape:{...landscape,...invalid}}),/landscape|landing/)
}
console.log('PASS ground plan, slopes, surfaces and rejection of malformed landscapes')

check(file({...island,spawn:[800,-400,0]}),/^OK2 Original Island Current 625 START 800 -400 0\s+DEFAULT/,0)
check(file({...island,spawn:[2000001,0,0]}),/spawn/)
check(file({...island,spawn:[0,0]}),/JSON/)

import {spawnSync} from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
import {setTimeout as wait} from 'node:timers/promises'
const root=path.resolve(fs.mkdtempSync('target/isolated-'),'Win64')
const loc=(...p)=>path.join(root,...p)
for(const dir of ['maps','MockCampaign','ue4ss/Mods/shared/UEHelpers','ue4ss/Mods/LuttMaps/Scripts'])fs.mkdirSync(loc(dir),{recursive:true})
for(const file of ['lutt-bridge.exe','lutt_loader.dll'])fs.copyFileSync('target/release/'+file,loc(file))
fs.copyFileSync('target/dummy.exe',loc('LightUpTheTown-Win64-Shipping.exe'))
fs.writeFileSync(loc('ue4ss/UE4SS.dll'),'fixture')
fs.writeFileSync(loc('ue4ss/UE4SS.log'),'original')
fs.writeFileSync(loc('ue4ss/UE4SS-settings.ini'),'[Overrides]\nModsFolderPath = other\n+ModsFolderPaths = extra\n[General]\nUseCache = 1\n')
fs.writeFileSync(loc('ue4ss/Mods/shared/UEHelpers/UEHelpers.lua'),'fixture')
for (const script of ['main','runtime','session']) fs.writeFileSync(loc('ue4ss/Mods/LuttMaps/Scripts',script+'.lua'),'')
fs.writeFileSync(loc('MockCampaign/existing.sav'),'untouched')
const host=(...args)=>spawnSync(loc('lutt-bridge.exe'),args,{encoding:'utf8',windowsHide:true,timeout:10000}).stdout.trim()
for(const level of ['Tutorial_Home','Suburb02']){
 const payload=Buffer.from(JSON.stringify({meta:{name:level},environment:{level,preset:'Original',anchor:'World'},actors:[]}))
 const h=Buffer.alloc(16);h.write('LUTTMAP');h.writeUInt32LE(2,8);h.writeUInt32LE(payload.length,12)
 fs.writeFileSync(loc('maps',level+'.luttmap'),Buffer.concat([h,payload,createHash('sha256').update(h).update(payload).digest()]))
}
const entries=host('list').split(/\r?\n/).filter(r=>r!=='END').map(r=>r.split(' '))
assert.equal(entries.length,2)
assert.match(host('plan',entries[0][0]),/^ERROR/)
assert.match(host('play','0'.repeat(64)),/^ERROR/)
for(const [index,resume] of [[0,false],[1,false],[0,true]]){
 const [id,level]=entries[index]
 const result=loc('maps/Profiles',id,'result.txt')
 if(fs.existsSync(result))fs.unlinkSync(result)
 assert.match(host('play',id),/^RUN \d+\r?\nOK$/)
 for(let i=0;i<80&&!fs.existsSync(result);i++)await wait(100)
 await wait(250)
 assert.match(fs.readFileSync(result,'utf8'),new RegExp('^'+resume+' OK2 Original World '+level+' 0'))
 assert.deepEqual(fs.readdirSync(loc('MockCampaign')),['existing.sav'])
 assert.equal(fs.readFileSync(loc('MockCampaign/existing.sav'),'utf8'),'untouched')
}
assert.equal(fs.readFileSync(loc('ue4ss/UE4SS.log'),'utf8'),'original')
const runtime=fs.readdirSync(root).filter(n=>n.startsWith('LuttPlay-'))
assert.equal(runtime.length,1)
const settings=fs.readFileSync(loc(runtime[0],'UE4SS-settings.ini'),'utf8')
assert.doesNotMatch(settings,/other|extra|UseCache = 1/)
assert.match(settings,/\[Overrides\]\r?\nModsFolderPath =\r?\nControllingModsTxt =\r?\n\[General\]/)
const first=loc('maps/Profiles',entries[0][0],'Saved/SaveGames')
fs.unlinkSync(path.join(first,'user_0.sav'))
assert.match(host('play',entries[0][0]),/Incomplete custom save/)
assert.equal(fs.readFileSync(path.join(first,'MasterSaveData.sav'),'utf8'),entries[0][0])
console.log('PASS Windows low-integrity child, write/delete denial, two selected DLL plans and isolated resume')

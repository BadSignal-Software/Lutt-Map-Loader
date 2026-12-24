import {spawnSync} from 'node:child_process'
import fs from 'node:fs'
import assert from 'node:assert/strict'
import path from 'node:path'
import {createHash} from 'node:crypto'
const root=fs.mkdtempSync('target/library-')
const exe=path.resolve(root,'lutt-bridge.exe')
fs.copyFileSync('target/release/lutt-bridge.exe',exe)
const run=(...args)=>spawnSync(exe,args,{encoding:'utf8',windowsHide:true}).stdout.trim()
assert.equal(run('list'),'END')
const folder=path.join(root,'maps')
fs.mkdirSync(folder)
const data=name=>{
 const payload=Buffer.from(JSON.stringify({meta:{name},environment:{level:'Current',preset:'Original',anchor:'Island'},actors:[]}))
 const buf=Buffer.alloc(16);buf.write('LUTTMAP');buf.writeUInt32LE(2,8);buf.writeUInt32LE(payload.length,12)
 return Buffer.concat([buf,payload,createHash('sha256').update(buf).update(payload).digest()])
}
const file=path.join(folder,'active.luttmap')
fs.writeFileSync(file,data('First map'))
fs.writeFileSync(path.join(folder,'second.luttmap'),data('Second map'))
fs.writeFileSync(path.join(folder,'bad.luttmap'),'broken')
const rows=run('list').split(/\r?\n/)
assert.equal(rows.length,3)
const first=rows.find(r=>r.endsWith('First map')).split(' ')[0]
fs.writeFileSync(file,data('Updated'))
assert.match(run('trash',first),/^ERROR/)
assert.match(run('trash','../test'),/^ERROR/)
fs.writeFileSync(file,data('First map'))
assert.equal(run('trash',first),'OK')
assert.equal(fs.readdirSync(path.join(folder,'Trash')).length,1)
assert.match(run('list'),/Second map/)
assert(!fs.existsSync(file))
console.log('PASS library, invalid files, stale selection, trash and second map preservation')

'use strict';
// LuCI view events and RPC payloads, without a browser or network.
const fs=require('fs'), assert=require('assert');
const dir=__dirname+'/root';
const code=fs.readFileSync(dir+'/www/luci-static/resources/view/vlan-manager.js','utf8');
const nodes={}, calls=[];
const tick=()=>new Promise(resolve=>setImmediate(resolve));
let state='', edits={};
const uci={changes:async()=>edits}, digest='b'.repeat(64);
const rpc={declare:({method,params})=>async(...values)=>{
    const a=Object.fromEntries(params.map((k,i)=>[k,values[i]]));
    calls.push({method,...a});
    if(method==='trial')state='testing';
    if(method==='rollback')state='reverted';
    if(method==='confirm')state='saved';
    return {ok:1,message:method==='status'?'Demo\nPort lan1 up\nPort lan2 down\nReserved spare3 on br-extra\n'+
        (state?'Trial abc123   '+state+'   test\nTimer 888 seconds':''):'OK\nReview '+digest};
}};
function E(tag,attrs={},children=[]){
    const node={tag,...attrs,children,handlers:{},value:attrs.value||'',style:{},
        addEventListener(event,fn){this.handlers[event]=fn;},appendChild(child){this.children.push(child);}};
    if(tag==='select'){node.options=children;node.value=children[0].value;}
    if(node.id)nodes[node.id.substring(3)]=node;
    return node;
}
const view=Function('view','rpc','poll','uci','E','_',code)({extend:v=>v},rpc,{add(){}},uci,E,x=>x);
function edit(id,v){
    if(typeof v==='boolean')nodes[id].checked=v;else nodes[id].value=v;
    nodes[id].handlers.change();
}
async function click(id){assert(!nodes[id].disabled,id);nodes[id].click();await tick();}
function latest(method){return calls.filter(c=>c.method===method).pop();}
(async()=>{
    view.render(await view.load());
    assert(!nodes['port-spare3']);
    edit('stage','convert');edit('ip','10.0.1.21');edit('peer','10.0.1.1');
    edits={network:[['set','lan','device','br-lan']]};
    await click('preview');
    assert(!latest('plan'));
    edits={};
    await click('preview');
    assert(nodes.start.disabled);
    await click('cancel');
    assert(!latest('trial'));
    edit('stage','router');edit('net','cctv');edit('ip','10.77.40.1');
    edit('port-lan1','tag');edit('port-lan2','access');edit('protect','lan1');edit('uplink','lan1');
    await click('preview');
    let plan=latest('plan');
    assert.deepStrictEqual([plan.vid,plan.tagged,plan.access,plan.dhcp],['40','lan1','lan2','no']);
    assert.deepStrictEqual([plan.protect,plan.uplink],['lan1','lan1']);
    edit('approve',true);edit('ip','10.1.1.1');
    assert(nodes.start.disabled);
    await click('preview');edit('approve',true);await click('start');
    assert(nodes.save.disabled);
    assert.strictEqual(latest('trial').review,digest);
    state='applying';
    await click('refresh');
    assert(nodes.tested.disabled&&nodes.save.disabled);
    state='saving';
    await click('refresh');
    assert(nodes.stop.disabled);
    state='testing';
    await click('refresh');
    assert(!nodes.tested.disabled&&!nodes.tested.checked);
    await click('stop');
    assert.strictEqual(latest('rollback').token,'abc123');
    edit('stage','address');
    edit('ip','10.77.99.5');edit('peer','10.77.99.10');await click('preview');
    assert.strictEqual(latest('plan').vid,'99');
    edit('stage','wifi');edit('net','guest');await click('preview');
    nodes.pass.value=nodes.repeat.value='test-pass';
    edit('approve',true);await click('start');
    assert(!nodes.pass.value&&!nodes.repeat.value);
    assert(nodes.save.disabled);
    edit('tested',true);await click('save');
    assert.strictEqual(latest('confirm').token,'abc123');
    console.log('PASS stage selection, port roles, cancel, preview invalidation, explicit stop, password clearing, gated save');
})().catch(e=>{console.error(e);process.exitCode=1;});

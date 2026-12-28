'use strict';
'require view';
'require rpc';
'require poll';
'require uci';

function api(method, params) {
    return rpc.declare({ object: 'vlan-manager', method: method, params: params, expect: { '': {} } });
}
var args = ['stage','profile','vid','tagged','access','ip','peer','dhcp','ssid','band','uplink','protect'];
var statusCall = api('status', []);
var planCall = api('plan', args);
var trialCall = api('trial', args.concat(['key','approval','review']));
var saveCall = api('confirm', ['token']);
var stopCall = api('rollback', ['token']);
function field(label, element) {
    return E('div', { 'class': 'cbi-value' }, [
        E('label', { 'class': 'cbi-value-title', 'for': element.id }, label),
        E('div', { 'class': 'cbi-value-field' }, [element])
    ]);
}
function select(id, choices) {
    return E('select', { id: id, 'class':'cbi-input-select' }, choices.map(function(pair) {
        return E('option', { value:pair[0] }, pair[1]);
    }));
}
function input(id, hint, type) {
    return E('input', { id:id, type:type || 'text', placeholder:hint, autocomplete:type === 'password' ? 'new-password' : 'off' });
}
function button(id, label, style, fn) {
    return E('button', { id:id, type:'button', 'class':'cbi-button ' + style, 'click':fn }, label);
}
function show(el, yes) { el.style.display = yes ? '' : 'none'; }
function note() { return E('pre', { 'style':'white-space:pre-wrap;overflow-wrap:anywhere' }); }
return view.extend({
    load:function() { return statusCall(); },
    render:function(initial) {
        var busy=false, active=false, token='', ready=false, previewed='', review='', pending=false, stopping=false;
        var stage=select('vm-stage',[
            ['',_('Select one stage…')], ['convert',_('Convert a fresh router to a wired AP')],
            ['router',_('Main router · add one VLAN')], ['ap',_('AP · add one VLAN')],
            ['ports',_('Extend an existing bridge VLAN to new ports')],
            ['wifi',_('Add one Wi-Fi network')], ['address',_('Add a management address on an AP')]
        ]);
        var profiles=[['iot','IoT'],['guest','Guest'],['cctv','CCTV'],['mgmt','Management'],['custom','Custom'],['home','Home']];
        var profile=select('vm-net',profiles), number=input('vm-id','2 – 4094');
        var address=input('vm-ip',''), peer=input('vm-peer',_('Optional'));
        var dhcp=select('vm-dhcp',[['no',_('Static addresses')],['yes',_('DHCP · .100 to .199')]]);
        var ssid=input('vm-ssid',_('Network name'));
        var band=select('vm-band',[['all',_('Both available bands')],['2g','2.4 GHz'],['5g','5 GHz']]);
        var secret=input('vm-pass',_('8–63 printable ASCII characters'),'password');
        var repeat=input('vm-repeat',_('Repeat password'),'password');
        var approved=input('vm-approve','','checkbox'), tested=input('vm-tested','','checkbox');
        var header=note(), detail=note(), hints=note(), ports=[];
        var role=field(_('Network'),profile), vid=field(_('VLAN ID'),number);
        var ipLabel=E('span'), peerLabel=E('span');
        var ipRow=field(ipLabel,address), peerRow=field(peerLabel,peer), pools=field(_('Address assignment'),dhcp);
        var radio=E('div',{},[field(_('SSID'),ssid),field(_('Band'),band)]);
        var keys=E('div',{},[
            E('p',{},_('Use trusted HTTPS or run vlan-manager setup over SSH for password entry.')),
            field(_('Password'),secret),field(_('Repeat password'),repeat)
        ]);
        var portRows=E('div',{},[E('h4',{},_('Ethernet ports'))]);
        var choices=[];
        (initial.message||'').split('\n').forEach(function(line){
            var m=line.match(/^Port ([A-Za-z0-9_-]+) (up|down)$/);
            if (m) choices.push([m[1],m[1]+' · '+m[2]]);
        });
        var uplink=select('vm-uplink',[['',_('Automatic for one AP trunk')]].concat(choices));
        var protect=select('vm-protect',[['',_('Select a Home port')],['local',_('Independent console access')]].concat(choices));
        var protectedRow=field(_('Keep management on'),protect);
        var trunk=E('div',{},[portRows,field(_('Required tagged link'),uplink),protectedRow,E('p',{},_('Tag uplinks and downstream trunks. Access removes Home from the chosen port. Leave ports used by existing services unchanged unless deliberately moving them.'))]);
        var preview=button('vm-preview',_('Preview this stage'),'cbi-button-action',function() {
            reset();
            send(planCall, values(), true);
        });
        var cancel=button('vm-cancel',_('Stop without applying'),'',function() {
            stage.value=''; changed(true);
            detail.textContent=_('No changes applied. Saved stages stay in place.');
        });
        var start=button('vm-start',_('Start 15-minute trial'),'cbi-button-apply',function() {
            var data=values();
            if (!approved.checked || JSON.stringify(data)!==previewed) return;
            if (stage.value==='wifi' && (!/^[ -~]{8,63}$/.test(secret.value) || repeat.value!==secret.value)) {
                detail.textContent=_('Enter the same valid password twice.'); return;
            }
            pending=true;
            data.push(stage.value==='wifi' ? secret.value : '',stage.value==='convert'?'CONVERT':'TRIAL',review);
            reset();
            send(trialCall,data);
        });
        var approval=E('div',{},[keys,E('p',{},[E('label',{},[approved,' ',_('I checked the preview and have wired recovery access. A factory conversion is disconnected from the existing network.')])]),start]);
        var save=button('vm-save',_('Save this stage'),'cbi-button-positive',function() {
            if (ready && tested.checked) send(saveCall,[token]);
        });
        var stop=button('vm-stop',_('Stop and roll back'),'cbi-button-negative',function() {
            if (active) send(stopCall,[token]);
        });
        var controls=E('div',{},[
            E('p',{},_('Verify management access, isolation, WANs, VPNs and affected services. Test each Wi-Fi band with a client, including password, DHCP lease and DNS where applicable. For a conversion, reconnect at the new address before saving.')),
            E('p',{},[E('label',{},[tested,' ',_('I verified this stage on the device.')])]),save,' ',stop
        ]);
        var form=E('div',{},[field(_('Stage'),stage),hints,role,vid,ipRow,peerRow,pools,trunk,radio,preview,' ',cancel]);
        function values() {
            var s=stage.value, n=s==='address'?'mgmt':profile.value, r=s==='router', a=s==='ap'||s==='ports', w=s==='wifi', c=s==='convert';
            function list(value) { return ports.filter(function(p){return p.pick.value===value;}).map(function(p){return p.name;}).join(','); }
            return [s,c?'':n,c||n==='home'?'':number.value,(a||r)?list('tag'):'',(a||r)?list('access'):'',
                w||a?'':address.value,(r&&['guest','iot'].indexOf(n)<0)||s==='address'||c?peer.value:'',
                r?dhcp.value:'no',w?ssid.value:'',w?band.value:'all',(a||r)?uplink.value:'',(a||r)&&list('access')?protect.value:''];
        }
        function reset() {
            approved.checked=false;
            secret.value=repeat.value='';
            previewed=review='';
        }
        function changed(defaults) {
            reset();
            detail.textContent='';
            var s=stage.value, r=s==='router', a=s==='ap'||s==='ports', w=s==='wifi', c=s==='convert', m=s==='address';
            var ids={guest:'30',iot:'20',mgmt:'99',cctv:'40',custom:'',home:''};
            if (m) profile.value='mgmt';
            if ((w && profile.value==='mgmt') || (!w && profile.value==='home')) profile.value='iot';
            var n=profile.value;
            Array.prototype.forEach.call(profile.options,function(o){o.disabled=(o.value==='home'&&!w)||(o.value==='mgmt'&&w);});
            if (defaults) {
                number.value=ids[n];
                address.value=peer.value=uplink.value=protect.value='';
                address.placeholder=c?'AP IPv4':m?'AP management IPv4':'Private IPv4 ending in .1';
                peer.placeholder=c?'Gateway IPv4':m?'Admin IPv4 on management VLAN':_('Optional single Home IP');
                ssid.value={guest:'Guest',iot:'IoT',cctv:'CCTV'}[n]||'';
                dhcp.value=n==='guest'||n==='iot'?'yes':'no';
                ports.forEach(function(p){p.pick.value='keep';});
            }
            hints.textContent=({
                convert:_('Disconnect WAN and upstream cables. Connect a wired PC with a static address. Home moves to the new IP. No Wi-Fi or VLANs are added in this stage.'),
                router:_('One private IPv4 /24 per VLAN. Guest and IoT get WAN access. CCTV, Management and Custom stay local.'),
                ap:_('Add one tagged VLAN to an AP. Configure the upstream router and switch first.'),
                ports:_('Choose only new members. Existing trunks and access ports stay as configured.'),
                wifi:_('Choose Home or a configured bridge VLAN. Each network can be tested independently.'),
                address:_('Add a second address to an existing AP management VLAN. Home management remains available.')
            })[s]||'';
            ipLabel.textContent=c?_('New AP IP'):m?_('AP management IP'):_('VLAN gateway');
            peerLabel.textContent=c?_('Router IP'):m?_('Trusted management PC'):n==='mgmt'?_('Admin IP on Management or Home'):_('Trusted Home host');
            show(hints,!!s); show(role,r||a||w); show(vid,m||r||a||(w&&n!=='home'));
            show(ipRow,r||m||c); show(peerRow,m||c||(r&&n!=='iot'&&n!=='guest'));
            show(protectedRow,ports.some(function(p){return p.pick.value==='access';}));
            show(pools,r); show(trunk,r||a); show(radio,w); show(keys,w);
            update();
        }
        function update() {
            show(form,!active);
            show(controls,active);
            show(approval,!!previewed&&!active);
            start.disabled=busy||active||!approved.checked||!previewed;
            preview.disabled=busy||!stage.value||active;
            cancel.disabled=busy;
            save.disabled=busy||!ready||!tested.checked;
            tested.disabled=busy||!ready;
            stop.disabled=busy||!active||stopping;
            [stage,profile,number,address,peer,dhcp,ssid,band,uplink,protect].concat(ports.map(function(p){return p.pick;})).forEach(function(el){el.disabled=busy||active;});
        }
        function paint(result) {
            var raw=result.message||_('Status unavailable.');
            header.textContent=raw;
            var m=raw.match(/^Trial ([A-Za-z0-9]+)\s+(\w+)/m);
            var was=active;
            if (!m || token!==m[1]) tested.checked=false;
            token=m?m[1]:'';
            active=!!m&&!/^(saved|reverted|aborted)$/.test(m[2]);
            var time=raw.match(/^Timer (\d+)/m);
            ready=active&&m[2]==='testing'&&time&&+time[1]>60&&raw.indexOf('Guard inactive')<0;
            if (!ready) tested.checked=false;
            stopping=active&&(m[2]==='saving'||m[2]==='restoring');
            if (active) { pending=false; reset(); }
            if (was&&!active) {
                stage.value=''; tested.checked=false; changed(true);
                detail.textContent=m&&m[2]==='saved'?_('Stage saved. Stop here or choose another stage.'):_('Trial ended. Check status above.');
            }
            update();
        }
        function refresh() {
            return statusCall().then(paint).catch(function() {
                ready=false; tested.checked=false;
                header.textContent=_('Connection interrupted. Reconnect at the address in the preview. The rollback timer runs on the device.');
                update();
            });
        }
        function send(fn,data,isPlan) {
            if (busy) return;
            busy=true; update();
            detail.textContent=_('Checking device…');
            var check=(isPlan||fn===trialCall)?uci.changes():Promise.resolve({});
            check.then(function(changes) {
                if (Object.keys(changes).some(function(k){
                    return ['network','firewall','wireless','dhcp'].indexOf(k)>=0&&changes[k].length;
                })) {
                    reset();
                    return {ok:0,message:_('Resolve pending LuCI edits before starting a trial.')};
                }
                return fn.apply(null,data);
            }).then(function(res) {
                detail.textContent=res.message||_('Check status.');
                if (isPlan&&res.ok===1) {
                    var id=(res.message||'').match(/^Review ([0-9a-f]{64})$/m);
                    if (id) {review=id[1]; previewed=JSON.stringify(data);}
                    else detail.textContent=_('Missing preview identifier. Check the installed version.');
                }
                if (fn===trialCall&&!res.ok) pending=false;
            }).catch(function() {
                detail.textContent=_('No reply. Check device status before retrying. For conversion, reconnect at the new IP.');
            }).then(refresh).then(function(){busy=false;update();});
        }
        (initial.message||'').split('\n').forEach(function(line){
            var m=line.match(/^Port ([A-Za-z0-9_-]+) (up|down)$/);
            if (!m) return;
            var pick=select('vm-port-'+m[1],[['keep',_('Keep unchanged')],['tag',_('Tagged trunk')],['access',_('Untagged access · remove from Home')]]);
            pick.addEventListener('change',function(){changed(false);});
            ports.push({name:m[1],pick:pick});
            portRows.appendChild(field(m[1]+' · '+m[2],pick));
        });
        [stage,profile].forEach(function(el){el.addEventListener('change',function(){changed(true);});});
        [number,address,peer,ssid,dhcp,band,uplink,protect].forEach(function(el){
            el.addEventListener('change',function(){changed(false);});
            el.addEventListener('input',function(){changed(false);});
        });
        [approved,tested].forEach(function(el){el.addEventListener('change',update);});
        changed(true); paint(initial);
        poll.add(function(){if (!busy&&(active||pending)) return refresh();},5);
        return E('div',{'class':'cbi-map'},[
            E('h2',{},_('VLAN Manager')),
            E('p',{},_('One device. One stage at a time. Preview first, then test for 15 minutes. Stopping a trial keeps earlier saved stages.')),
            header,button('vm-refresh',_('Refresh status'),'',refresh),E('hr'),form,detail,approval,controls
        ]);
    },
    handleSave:null, handleSaveApply:null, handleReset:null
});

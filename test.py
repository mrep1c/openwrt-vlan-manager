#!/usr/bin/env python3
"""Disposable offline integration tests. Pass the unpacked OpenWrt UCI source path."""
import os, sys, subprocess, tempfile, shutil, pathlib, re, json, time
from pathlib import Path
if not __debug__ or os.geteuid()==0:
    raise SystemExit("Run unprivileged with assertions enabled.")
work = tempfile.TemporaryDirectory(prefix='vlan-manager-test-')
root = Path(work.name)
assets = Path(__file__).resolve().parent / 'root'
def put(name, data='', mode=0o600):
    f = root / name.lstrip('/')
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(data)
    f.chmod(mode)
    return f
src = root / "source"
shutil.copytree(sys.argv[1], src)
(src/'uci_config.h').touch()
header = src / 'uci.h'
def adapt(text):
    return re.sub(r'(?<![a-z0-9])/(?:etc|var|tmp|sys|usr/sbin|root)(?=/)',lambda m: str(root)+m[0],text)
header.write_text(adapt(header.read_text()))
(root / 'bin').mkdir()
subprocess.run(['cc','-I.', 'cli.c','libuci.c','file.c','util.c','delta.c','parse.c','-o',str(root/'bin/uci')],check=True,cwd=src)
env=dict(os.environ,PATH=str(root/'bin')+':'+os.environ['PATH'],R=str(root))
def stub(name, script):
    return put(name if '/' in name else 'bin/'+name, '#!/bin/sh\n'+script+'\n',0o700)
# Fix the simulated root's UID check for an unprivileged test runner.
backend=(assets/'usr/sbin/vlan-manager').read_text()
lib=(assets/'usr/share/vlan-manager/connections.sh').read_text()
main=adapt(backend.replace('. /usr/share/vlan-manager/connections.sh',lib)).replace('#!/bin/sh','#!/bin/busybox ash').replace('$(id -u)','0').replace('$3==0 ', '$3=='+str(os.getuid())+' ')
main=main.replace('/proc/sys/net/bridge',str(root/'proc/sys/net/bridge'))
main=main.replace('/proc/$ancestor/',str(root/'proc')+'/$ancestor/')
main=main.replace('/proc/$pid/',str(root/'proc')+'/$pid/')
for applet in ('ip','sleep','pidof'):
    main = re.sub(r'(?<![\w/-])'+applet+r'(?= )',str(root/'bin'/applet),main)
entry=put('usr/sbin/vlan-manager',main,0o700)
prompt=put('bin/prompt',main.replace('</dev/tty','').replace('>/dev/tty','').replace('read -rs','read -r'),0o700)
def run(*args, data=None, ok=True, cmd=entry):
    r=subprocess.run([str(cmd),*args],input=data,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=45)
    assert (r.returncode==0)==ok,(args,r.returncode,r.stdout)
    if cmd in (entry,prompt): assert 'test-pass' not in r.stdout
    return r.stdout

stub('jsonfilter',r"""case "$2" in
    '@.dnsmasq.'*) if [ ! -e "$R/stale-pool" ]; then echo 763; echo 764; fi; exit;;
    *'.interfaces['*)
        case "$2" in *radio0*) dev=r0;; *radio1*) [ ! -e "$R/missing-band" ] || exit 1; dev=r1;; esac
        case "$2" in *guest_radio*) echo "${dev}a";; *iot_radio*) echo "${dev}b";; esac; exit;;
    '@.up') cut -d' ' -f1; exit;;
    '@.l3_device') cut -d' ' -f2; exit;;
esac
python3 -c 'import sys,json; print(json.load(sys.stdin).get(sys.argv[1][2:],""))' "$2" """)
stub('wg','''[ -e "$R/uplinks" ] || exit 0
case "$2:$3" in
    interfaces:) echo vpn;;
    vpn:public-key) cat "$R/pub";;
    vpn:allowed-ips) cat "$R/mapping";;
    *) exit 1;;
esac''')
stub('pidof','''test -f "$R/$1.active" || exit 1
if [ "$1" = dnsmasq ]; then
    cat "$R/current-pid" 2>/dev/null || echo 765
fi''')
for daemon in ['dnsmasq','odhcpd']:
    stub('/etc/init.d/'+daemon,'''svc=$(basename "$0")
case "$1" in
enabled) test -e "$R/$svc.enabled";;
enable) touch "$R/$svc.enabled";;
disable) rm -f "$R/$svc.enabled";;
stop) rm -f "$R/$svc.active";;
restart|start) touch "$R/$svc.active";;
reload)
    if [ "$svc" = dnsmasq ] && [ ! -e "$R/stale-process" ]; then
        if [ "$(pidof dnsmasq)" = 765 ]; then echo 766 >"$R/current-pid"; else echo 765 >"$R/current-pid"; fi
    fi;;
esac''')
stub('/etc/init.d/firewall','''case "$1" in
enabled) test -e "$R/enabled";;
enable) touch "$R/enabled";;
disable) rm -f "$R/enabled";;
esac''')
stub('ip','''if [ "$2" = route ]; then
    cat "$R/routes"
    if [ -e "$R/home_default" ]; then echo "default via 10.71.8.1 dev $(cat "$R/live")"; fi
    exit
fi
for name in lan guest iot cctv mgmt v123; do
 if [ "$(uci -q get network.$name.device)" = "$5" ]; then
    addr=$(uci -q get network.$name.ipaddr)
    if [ -n "$addr" ]; then echo "inet $addr/24"; elif [ "$name" = lan ]; then echo "inet $(cat "$R/addr")"; fi
    exit 0
 fi
done''')
stub('nft',r'''[ -e "$R/active" ] || exit 1
case "$5" in
    forward) echo 'type filter hook forward priority filter; policy drop;'
        if [ -e "$R/allow" ]; then echo 'counter packets 0 bytes 0 accept'; fi;;
    input_lan) echo 'jump accept_from_lan';;
esac
for z in iot guest mgmt cctv v123; do
    dev=$(uci -q get "network.$z.device") || continue
    case "$5" in
        input|forward)
            if [ -f "$R/missing-$5-$z" ]; then continue; fi
            echo "iifname \"$dev\" jump ${5}_$z";;
        "forward_$z")
            for rule in private internet; do uci -q get "firewall.vm_${z}_$rule.name" || :; done;;
    esac
done''')
put('routes','10.71.8.0/24 dev br-lan\n10.2.0.0/16 dev vpn\n')
conf=put('var/etc/dnsmasq.conf.test',''.join(
    f'dhcp-range=set:{z},10.71.{v}.100,10.71.{v}.199,255.255.255.0,4h\ndhcp-option={z},6,10.71.{v}.1\n'
    for z,v in [('guest',30),('iot',20)]))
for pid in (765,766):
    put(f'proc/{pid}/comm','dnsmasq\n')
    put(f'proc/{pid}/stat',f'{pid} (dnsmasq) S 764\n')
    put(f'proc/{pid}/cmdline',f'dnsmasq\0-C\0{conf}\0')
put('etc/config/dhcp',"config dhcp lan\n option interface lan\n option ignore 1\n")
stub('fw4','''case "$1" in start|reload) touch "$R/active";; stop) rm -f "$R/active";; check) test ! -e "$R/fail";; esac''')
stub('wifi','''echo 1 >"$R/sys/class/net/br-lan/bridge/vlan_filtering"
if [ -e "$R/drop_overlay" ]; then rmdir "$R/sys/class/net/br-stream/brif/overlay7" "$R/sys/class/net/overlay7" 2>/dev/null || :; fi
echo reload >>"$R/reloads"''')
stub('hostapd_cli','''echo wpa=2
if [ -e "$R/bad-auth" ]; then echo key_mgmt=NONE; else echo key_mgmt=WPA-PSK; fi''')
stub('iw','''echo "type AP"
case "$2" in r?a) echo 'ssid Guest';; r?b) echo 'ssid IoT';; esac''')
stub('bridge','''if [ "$1" = -d ]; then echo 'isolated on'; exit; fi
case "$4" in
r?a) echo "$4 30 PVID Egress Untagged";;
r?b) echo "$4 20 PVID Egress Untagged";;
edge1) echo "$4 40 PVID Egress Untagged";;
edge2) echo "$4 99 PVID Egress Untagged";;
*) echo "$4 1 PVID Egress Untagged
        20
        30
        40
        99
        123";;
esac''')
stub('sleep','''if [ "$1" = 900 ]; then
    for x in $(seq 1 1200); do [ ! -f "$R/expire" ] || exit 0; /bin/sleep 0.05; done
elif [ "$1" = 2 ]; then /bin/sleep 0.1
elif [ "$1" = 1 ]; then /bin/sleep .04
elif [ "$1" = 5 ]; then /bin/sleep .02; fi''')
stub('ubus',r'''if [ "$1" = -t ]; then shift 2; fi
if [ "$1" = list ]; then
    echo network.interface.lan
    if [ -d "$R/sys/class/net/br-stream" ]; then
        echo network.interface.overlay7
        echo network.interface.streamnet
    fi
    if [ -e "$R/uplinks" ]; then
        echo network.interface.wan
        echo network.interface.wanb
        echo network.interface.vpn
        echo network.interface.backup
        echo network.interface.dynamic6
    fi
    exit
fi
if [ "$2" = network.wireless ]; then echo '{}'; exit; fi
if [ "$3" = status ]; then
    name=${2##*.}
    case "$name" in
        lan) dev=$(cat "$R/live" 2>/dev/null || uci get network.lan.device);;
        streamnet) dev=br-stream;;
        overlay7) dev=overlay7;;
        wan) dev=ppp0;;
        wanb) dev=ppp1;;
        dynamic6) dev=ppp1;;
        vpn) dev=vpn;;
        backup) echo false; exit;;
        *) exit 1;;
    esac
    if [ -f "$R/lost-$name" ]; then echo false; else echo "true $dev"; fi
    exit
fi
case "$2:$3" in
network:reload)
    uci get network.lan.device >"$R/live"
    if [ -e "$R/hang" ] && [ -s "$R/tmp/.uci/network" ]; then
        touch "$R/blocked"
        /bin/sleep 40
    fi
    echo 1 >"$R/sys/class/net/br-lan/bridge/vlan_filtering"
    if [ -e "$R/disrupt" ] && [ -s "$R/tmp/.uci/network" ]; then touch "$R/lost-wanb"; else rm -f "$R/lost-wanb"; fi;;
network.interface.overlay7:up) mkdir -p "$R/sys/class/net/br-stream/brif/overlay7" "$R/sys/class/net/overlay7";;
service:add)
    which=$(printf '%s' "$4" | sed 's/.*"_\([a-z]*\)",.*/\1/')
    token=$(cat "$R/var/run/vlan-manager/current")
    "$R/usr/sbin/vlan-manager" "_$which" "$token" 9>&- </dev/null >>"$R/log" 2>&1 &
    echo $! > "$R/pid-$which";;
service:list) echo '{"running":true}';;
service:delete) if [ -f "$R/pid-guard" ]; then kill "$(cat "$R/pid-guard")" 2>/dev/null || :; fi;;
esac''')
put('tmp/sysinfo/model','Virtual device')
put('tmp/sysinfo/board_name','test,board')
put('etc/openwrt_release',"DISTRIB_RELEASE='25.12.7'\n")
put('addr','10.71.8.22/24')
for n in ['sys/class/net/br-lan.1','sys/class/net/overlay7','sys/class/net/ppp0','sys/class/net/ppp1','sys/class/net/vpn','var/run','tmp/.uci','root','sys/class/net/br-stream/brif/overlay7','sys/class/net/br-stream/brif/uplink9']:
    (root/n).mkdir(parents=True,exist_ok=True)
for port in ('edge0','edge1','edge2','wan'):
    (root/'sys/class/net/br-lan/brif'/port).mkdir(parents=True)
    put('sys/class/net/'+port+'/carrier','1')
put('sys/class/net/br-lan/bridge/vlan_filtering','1')
put('enabled')
put('active')
wireless="""config wifi-device radio0
 option band '2g'
config wifi-device radio1
 option band '5g'
config wifi-iface default_radio0
 option device radio0
 option mode ap
 option network lan
 option ssid Home
config wifi-iface default_radio1
 option device radio1
 option mode ap
 option network lan
 option ssid Home
config wifi-iface wifinet3
 option disabled '1'
"""
flat="""config device
 option name br-lan
 option type bridge
 list ports edge0
 list ports edge1
 list ports edge2
 list ports wan
config interface lan
 option proto static
 option device br-lan
"""
fw="""config defaults
 option forward REJECT
config zone
 option name lan
 option input ACCEPT
 option output ACCEPT
 option forward ACCEPT
 list network lan
 option masq '0'
"""
prepared=flat.replace('device br-lan','device br-lan.1')+"""config bridge-vlan home_ports
 option device br-lan
 option vlan 1
 list ports 'edge0:u*'
 list ports 'edge1:u*'
 list ports 'edge2:u*'
 list ports 'wan:u*'
config interface overlay7
 option proto vxlan
 option tunlink lan
 option vid 731
config interface streamnet
 option device br-stream
 option proto none
config device
 option type bridge
 option name br-stream
 list ports uplink9
 list ports overlay7
"""
fire=fw+" list network overlay7\n list network streamnet\n"
for z,i in [('guest',30),('iot',20)]:
    prepared+=f"""config bridge-vlan {z}_ports
 option device br-lan
 option vlan {i}
 list ports 'edge0:t'
config interface {z}
 option device br-lan.{i}
 option proto none
"""
    fire+=f"""config zone {z}
 option name {z}
 list network {z}
 option input DROP
 option output DROP
 option forward DROP
"""
w=put('etc/config/wireless',wireless)
f=put('etc/config/firewall',fire)
n=put('etc/config/network',prepared)
def check(*args):
    return run(*args,cmd=root/'bin/uci').strip()
def wait_for(state):
    for _ in range(140):
        out=run('status')
        if '   '+state+'   ' in out: return
        time.sleep(.08)
    raise Exception(out,(root/'log').read_text())
def trial(*ports,expect='testing'):
    run('_stdin',*ports,data=keys)
    wait_for(expect)
    return (root/'var/run/vlan-manager/current').read_text().strip()
keys="G'test-pass$ \\#\n"

def save(stage,*args):
    token=trial(stage,*args)
    run('confirm', token)
    assert check('changes')==''
    return token
def stop(token):
    run('stop',token)
    wait_for('reverted')
    assert check('changes')==''
def receipt(token):
    return root/('var/run/vlan-manager/t.'+token)
def wait_file(name):
    for _ in range(250):
        if (root/name).exists(): return
        time.sleep(.04)
    raise RuntimeError(name,run('status'))
assert 'Reserved uplink9 on br-stream' in run('status')
run('plan','ap','profile=cctv','tagged=edge0','access=uplink9',ok=False)
run('plan','ap','profile=cctv','tagged=edge0','access=edge0',ok=False)
run('plan','ap','profile=cctv','tagged=edge0','vid=30',ok=False)
run('plan','ap','profile=cctv','tagged=edge0','vid=4095',ok=False)
run('setup',cmd=prompt,data='q\n',ok=False)
check('set','network.lan.test=1')
run('plan','wifi','profile=guest','ssid=Guest',ok=False)
check('revert','network')
print('PASS preflights, cancellation and other bridge ports protected')
rpc_source=adapt((assets/'usr/libexec/rpcd/vlan-manager').read_text()).replace('/usr/share/libubox/jshn.sh',str(root/'jshn.sh'))
rpc=put('bin/ap-rpc',rpc_source,0o700)
put('jshn.sh',"""json_init() { :; }
json_add_int() { ok=$2; }
json_add_string() { msg=$2; }
json_dump() { echo "$ok $msg"; }
""")
assert set(json.loads(run('list',cmd=rpc)))=={'status','plan','trial','confirm','rollback'}
assert '1 Virtual' in run('call','status',cmd=rpc,data='{}')
args=dict(stage="wifi",profile="guest",ssid="Guest")
preview=run('call','plan',cmd=rpc,data=json.dumps(args))
assert 'WPA2' in preview,preview
args['review']=re.search(r'^Review ([0-9a-f]{64})',preview,re.M)[1]
assert run('call','trial',cmd=rpc,data=json.dumps(args)).startswith('0 ')
args.update(approval='TRIAL',key='test-pass!')
n.write_text(prepared+'\n# changed since preview\n')
assert 'Preview expired' in run('call','trial',cmd=rpc,data=json.dumps(args))
n.write_text(prepared)
pending=put('var/run/rpcd/uci-session/network','pending edit')
assert 'LuCI' in run('plan','ap','profile=cctv','tagged=edge0',ok=False)
pending.unlink()
result=run('call','trial',cmd=rpc,data=json.dumps(args))
assert result.startswith('1 ') and 'test-pass' not in result,result
wait_for('testing')
run('call','rollback',cmd=rpc,data=json.dumps(dict(token=(root/'var/run/vlan-manager/current').read_text().strip())))
wait_for('reverted')
print('PASS RPC preview, approval, hidden input and rollback using stub JSON utilities')
wifiargs=['wifi','profile=guest','ssid=Guest']
assert 'WPA2' in run('plan',*wifiargs)
w.write_text(wireless+"\nconfig wifi-iface existing\n option device radio0\n option ssid Guest\n option network guest\n option mode ap\n")
put('missing-band')
trial(*wifiargs,'band=5g',expect='reverted')
assert not check('changes') and 'guest_radio1' not in w.read_text()
(root/'missing-band').unlink()
w.write_text(wireless)
put('bad-auth')
trial(*wifiargs,expect='reverted')
(root/'bad-auth').unlink()
assert w.read_text()==wireless and not check('changes')
print('PASS wrong band and missing WPA2-PSK rejected')
(root/'bin/uci').rename(root/'bin/original-uci')
stub('uci','''if [ "$1" = commit ]; then
    if [ -e "$R/slow" ]; then
        touch "$R/saving"
        for i in $(seq 1 200); do [ ! -f "$R/continue" ] || break; /bin/sleep .05; done
    fi
    if [ -e "$R/fault-$2" ]; then
        "$R/bin/original-uci" "$@" || exit 2
        touch "$R/faulted-$2"
        exit 1
    fi
fi
exec "$R/bin/original-uci" "$@"''')
put('slow')
token=trial(*wifiargs)
p=subprocess.Popen([str(entry),'confirm',token],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
wait_file('saving')
assert 'Stop was not accepted' in run('stop',token,ok=False)
put('continue')
out=p.communicate(timeout=15)
assert p.returncode==0,out
wait_for('saved')
assert check('get','wireless.guest_radio1.network')=='guest'
assert not (receipt(token)/'wireless').exists()
assert not list((root/'var/run/vlan-manager').glob('t.*/saved.*'))
(root/'slow').unlink()
w.write_text(wireless)
print('PASS late Stop explicitly rejected during Save and final state verified')
def failed_save(pkg,*params):
    paths=[n,f,w,root/'etc/config/dhcp']
    original=[a.read_bytes() for a in paths]
    put('fault-'+pkg)
    token=trial(*params)
    run('confirm',token,ok=False)
    wait_for('reverted')
    (root/('fault-'+pkg)).unlink()
    (root/('faulted-'+pkg)).unlink()
    assert original==[a.read_bytes() for a in paths] and not check('changes')
    backup=Path((receipt(token)/'backup').read_text().strip())
    assert 'firewall enabled=' in (backup/'manifest').read_text()
    assert (backup/'progress').read_text().strip()=='reverted'
    assert 'writing '+pkg in run('status')
failed_save('wireless',*wifiargs)
print('PASS postcommit failure restores exact original wireless file')
put('drop_overlay')
t=trial(*wifiargs)
assert check('get','wireless.guest_radio0.key')==keys.strip()
assert (root/'sys/class/net/br-stream/brif/overlay7').exists()
run('confirm','wrong',ok=False)
stop(t)
assert w.read_text()==wireless
save(*wifiargs)
assert n.read_text()==prepared and f.read_text()==fire
run('plan',*wifiargs,ok=False)
t=trial('wifi','profile=iot','ssid=IoT','band=2g')
put('expire')
wait_for('reverted')
(root/'expire').unlink()
assert check('get','wireless.guest_radio1.network')=='guest'
assert 'iot_radio' not in w.read_text()
print('PASS Wireless stage, VXLAN recovery, stale token, save, timed rollback retains previous stage')
(root/'drop_overlay').unlink()
put('missing-forward-cctv')
trial('ap','profile=cctv','tagged=edge0',expect='reverted')
(root/'missing-forward-cctv').unlink()
assert not check('changes') and 'firewall binding' in run('status')
print('PASS missing firewall dispatch triggers recovery')
token=trial('ap','profile=cctv','tagged=edge0')
second_session=put('var/run/rpcd/uci-session/firewall','other edit')
run('confirm',token,ok=False)
wait_for('reverted')
assert second_session.read_text()=='other edit'
assert not (receipt(token)/'write.firewall').exists()
second_session.unlink()
print('PASS separate LuCI edit blocks save before any persistent write')
for flag in ['stop','expire']:
    put('hang')
    run('_stdin','ap','profile=cctv','tagged=edge0',data=keys)
    wait_file('blocked')
    if flag=='stop': run('stop')
    else: put('expire')
    wait_for('reverted')
    assert check('changes')=='' and n.read_text()==prepared and f.read_text()==fire
    for name in ('hang','blocked','expire'):
        (root/name).unlink(missing_ok=True)
print('PASS blocked reload interrupted by manual Stop and by timer expiry')
token=trial('ap','profile=cctv','tagged=edge0')
staged=(root/'tmp/.uci/network').read_bytes()
check('set','network.lan.foreign=1')
run('stop',token)
wait_for('attention')
assert check('changes','firewall') and check('get','network.lan.foreign')=='1'
assert 'Conflict in network' in run('status')
(root/'tmp/.uci/network').write_bytes(staged)
stop(token)
print('PASS conflicting edit preserves every package for explicit recovery')
run('plan','ap','profile=cctv','tagged=edge0','access=edge1',ok=False)
run('plan','ap','profile=cctv','tagged=edge0','access=edge1','protect=edge1',ok=False)
run('plan','ap','profile=cctv','tagged=edge0,wan',ok=False)
put('sys/class/net/edge0/carrier','0')
run('plan','ap','profile=cctv','tagged=edge0',ok=False)
put('sys/class/net/edge0/carrier','1')
token=trial('ap','profile=cctv','tagged=edge0')
put('sys/class/net/edge0/carrier','0')
run('confirm',token,ok=False)
wait_for('reverted')
put('sys/class/net/edge0/carrier','1')
print('PASS protect management, require uplink, detect lost carrier before save')
save('ap','profile=cctv','tagged=edge0')
save('ports','profile=cctv','access=edge1','protect=edge0')
assert check('get','network.cctv_ports.ports')=='edge0:t edge1:u*'
assert 'edge1' not in check('get','network.home_ports.ports')
assert check('get','network.overlay7.vid')=='731'
save('ap','profile=mgmt','tagged=edge0','access=edge2','protect=edge0')
save('address','profile=mgmt','ip=10.71.99.3','peer=10.71.99.10')
assert check('get','network.mgmt.ipaddr')=='10.71.99.3'
assert check('get','firewall.vm_mgmt_admin.dest_port')=='22 443'
assert check('get','network.lan.device')=='br-lan.1'
print('PASS CCTV and management access ports, VLAN 99 AP address, native management retained')
shutil.rmtree(root/'sys/class/net/br-stream')
put('addr','10.71.8.1/24')
put('sys/class/net/br-lan/bridge/vlan_filtering','0')
n.write_text(flat+""" option ipaddr 10.71.8.1
 option ip6assign 60
config interface wan
 option device eth1
 option proto dhcp
config interface wan6
 option device eth1
 option proto dhcpv6
""")
w.write_text(wireless.replace(" option band '2g'"," option band '2g'\n option disabled 1").replace(" option ssid Home"," option ssid OpenWrt\n option encryption none"))
f.write_text(fw)
dh=put('etc/config/dhcp',"config dhcp lan\n option interface lan\n option dhcpv4 server\nconfig dhcp wan\n option interface wan\n option ignore 1\n")
for daemon in ['dnsmasq','odhcpd']:
    put(daemon+'.enabled')
    put(daemon+'.active')
conv=['convert','ip=10.71.8.25','peer=10.71.8.1']
before=(n.read_text(),f.read_text(),dh.read_text())
run('plan','convert','ip=10.71.8.1','peer=10.71.8.1',ok=False)
run('plan',*conv)
assert before==(n.read_text(),f.read_text(),dh.read_text())
t=trial(*conv)
assert not (root/'dnsmasq.active').exists()
stop(t)
assert before==(n.read_text(),f.read_text(),dh.read_text())
assert (root/'dnsmasq.active').exists() and (root/'odhcpd.active').exists()
put('sys/class/net/br-lan/bridge/vlan_filtering','0')
save(*conv)
assert check('get','network.lan.ipaddr')=='10.71.8.25'
assert check('get','network.wan.auto')=='0' and check('get','network.wan6.auto')=='0'
assert check('get','dhcp.lan.ignore')=='1' and not (root/'dnsmasq.enabled').exists()
assert 'Disable open factory SSID' in run('plan','wifi','ssid=New Home','profile=home')
print('PASS factory conversion, rollback, DHCP service state and Home Wi-Fi preview')
put('sys/class/net/br-lan/bridge/vlan_filtering','0')
put('fail')
trial('ap','profile=iot','tagged=edge0,wan','uplink=edge0',expect='reverted')
assert check('changes')==''
(root/'fail').unlink()
put('home_default')
save('ap','profile=iot','tagged=edge0,wan','uplink=edge0')
(root/'home_default').unlink()
(root/'live').unlink()
assert check('get','network.iot_ports.ports')=='edge0:t wan:t'
assert check('get','network.lan.device')=='br-lan.1'
print('PASS firewall failure rollback and AP trunk with multiple tagged ports')
raw="""config interface lan
 option device eth0
 option proto static
 option ipaddr 10.71.8.1
config interface wan
 option device eth1
 option proto pppoe
config interface wanb
 option device eth2
 option proto pppoe
config interface vpn
 option proto wireguard
config wireguard_vpn example
 list allowed_ips '10.2.0.0/16'
"""
n.write_text(raw)
f.write_text(fw+"config zone\n option name wan\n option masq 1\n list network wan\n list network wanb\n")
dh.write_text("config dhcp lan\n option interface lan\n")
put('dnsmasq.active')
put('sys/class/net/eth0/carrier','1')
put('live','eth0')
put('uplinks')
put('pub','dummy-public-value')
put('mapping','synthetic-peer-map')
put('sys/class/net/vpn/flags','0x1001')
put('sys/class/net/tun44/flags','0x1001')
put('routes','default via 10.44.8.1 dev ppp0 table 11\ndefault dev ppp1 table 12\n10.2.0.0/16 dev vpn\n')
args=['router','profile=cctv','tagged=eth0','ip=10.71.40.1']
assert '1 WireGuard' in run('plan',*args)
f.write_text(f.read_text().replace('forward REJECT','forward ACCEPT'))
assert 'global firewall' in run('plan',*args,ok=False)
f.write_text(f.read_text().replace('forward ACCEPT','forward REJECT',1))
put('allow')
assert 'unrestricted' in run('plan',*args,ok=False)
(root/'allow').unlink()
n.write_text(raw+"config interface dormant\n option auto 0\n option ipaddr 10.71.38.1\n option netmask 255.255.240.0\n")
run('plan',*args,ok=False)
n.write_text(raw.replace(' list allowed_ips', ' option route_allowed_ips 1\n list allowed_ips 10.71.40.0/24\n list allowed_ips'))
run('plan',*args,ok=False)
n.write_text(raw)
print('PASS permissive policy, global accepts, offline subnets and WireGuard route conflicts refused')
guest=['router','profile=guest','tagged=eth0','ip=10.71.30.1','dhcp=yes']
put('stale-pool')
trial(*guest,expect='reverted')
assert 'dnsmasq' in run('status')
(root/'stale-pool').unlink()
put('stale-process')
trial(*guest,expect='reverted')
assert 'dnsmasq' in run('status')
(root/'stale-process').unlink()
for pkg in ('firewall','dhcp','network'):
    failed_save(pkg,*guest)
print('PASS stale DHCP file and postcommit failures at all three router write boundaries')
put('disrupt')
trial(*args,expect='reverted')
(root/'disrupt').unlink()
assert check('changes')=='' and n.read_text()==raw
print('PASS second WAN failure aborts trial and restores input files')
t=trial(*args)
put('mapping','modified-mapping')
run('confirm',t,ok=False)
wait_for('attention')
put('mapping','synthetic-peer-map')
stop(t)
assert check('changes')=='' and n.read_text()==raw
assert 'synthetic-peer-map' not in run('status')
print('PASS changing live WireGuard peers blocks commit and rolls back')
t=trial(*args)
put('sys/class/net/tun44/flags','0x1000')
run('confirm',t,ok=False)
wait_for('attention')
put('sys/class/net/tun44/flags','0x1001')
stop(t)
assert check('changes')==''
print('PASS non-netifd device protected')
run('plan',*conv,ok=False)
run('plan','router','profile=mgmt','tagged=eth0','ip=10.2.3.1',ok=False)
run('plan','router','profile=mgmt','tagged=eth1','ip=10.71.99.1',ok=False)
assert 'this router' in run('plan','router','profile=mgmt','tagged=eth0','ip=10.71.99.1','peer=10.71.99.10')
for name,num in [('guest',30),('iot',20),('mgmt',99),('cctv',40)]:
    args=['router','profile='+name,'tagged=eth0',f'ip=10.71.{num}.1']
    if num in [20,30]: args+=['dhcp=yes']
    else: args+=['peer=10.71.8.81']
    save(*args)
    assert check('get','network.'+name+'.device')=='eth0.'+str(num)
    assert check('get','firewall.'+name+'.forward')=='DROP'
    run('plan',*args,ok=False)
assert check('get','dhcp.guest.dhcp_option')=='6,10.71.30.1'
assert check('get','firewall.vm_mgmt_trusted.dest_port')=='22 443'
assert check('get','firewall.vm_cctv_trusted.src_ip')=='10.71.8.81'
assert 'vm_cctv_internet' not in f.read_text()
assert check('get','network.vpn.proto')=='wireguard' and check('get','network.wanb.device')=='eth2'
assert check('get','network.example.allowed_ips')=='10.2.0.0/16'
print('PASS single-LAN router, overlapping routes blocked, Guest/IoT DHCP, camera and management policy, dual WAN and VPN preserved')
(root/'uplinks').unlink()
put('live','br-lan')
n.write_text(flat)
put('sys/class/net/br-lan/bridge/vlan_filtering','0')
save('router','profile=custom','vid=123','ip=172.17.13.1','tagged=edge0')
assert check('get','network.v123.device')=='br-lan.123'
print('PASS DSA router with custom VLAN and private subnet')

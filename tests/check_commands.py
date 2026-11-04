"""Exercise the actual browser command builder with DOM values from its HTML."""
from html.parser import HTMLParser
from pathlib import Path
import json
import subprocess

root = Path(__file__).resolve().parents[1]
class Controls(HTMLParser):
    def __init__(self):
        super().__init__()
        self.nodes = {}
        self.select = None
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if a.get('id'):
            assert a['id'] not in self.nodes, 'Duplicate id: ' + a['id']
            self.nodes[a['id']] = {'value': a.get('value', ''), 'tagName': tag.upper(), 'options': []}
        if tag == 'select': self.select = a['id']
        if tag == 'option' and self.select:
            node = self.nodes[self.select]
            node['options'].append({'value': a.get('value', '')})
            if len(node['options']) == 1: node['value'] = a.get('value', '')
    def handle_endtag(self, tag):
        if tag == 'select': self.select = None

parser = Controls()
parser.feed((root / 'web/index.html').read_text())
script = r'''
const fs=require('fs'),vm=require('vm'),assert=require('assert/strict');
const nodes=JSON.parse(process.argv[1]);
for(const node of Object.values(nodes))Object.assign(node,{addEventListener(){},pause(){},load(){}});
const source=fs.readFileSync('web/app.js','utf8').replace("$('custom').value=show(visualArgs());setup();",'');
for(const m of source.matchAll(/\$\('([^']+)'\)/g))assert(nodes[m[1]],'Missing element '+m[1]);
const context={document:{getElementById:id=>nodes[id],querySelectorAll:()=>[]},console};vm.createContext(context);vm.runInContext(source,context);
const run=(text='command()')=>Array.from(vm.runInContext(text,context));
const set=(id,value)=>nodes[id].value=String(value);
let args=run();assert(args.includes('libx264'));assert.equal(args.at(-1),'output.mp4');assert(!args.includes('-t'));
set('duration',30);args=run('command(true)');assert.equal(args[args.indexOf('-t')+1],'10');
set('crop','16/9');set('rotation','90');set('denoise','combined');set('volume',3);set('normalize','on');set('audioFadeOut',2);set('gamma',1.08);set('sharpen',.5);
args=run();let vf=args[args.indexOf('-vf')+1];assert(vf.includes('iw\\,ih*16/9'));assert(vf.includes('transpose=1'));assert(vf.includes('nlmeans=s=2'));assert(vf.includes('atadenoise=s=5'));assert(vf.includes('gamma=1.08'));assert(vf.includes('unsharp'));
let af=args[args.indexOf('-af')+1];assert(af.includes('volume=3dB'));assert(af.includes('loudnorm'));assert(af.includes('st=28'));
args=run('command(true)');assert(args[args.indexOf('-af')+1].includes('st=8'));
set('codec','libx265');args=run();assert(args.includes('libx265'));assert(args.includes('hvc1'));
set('processing','copy');args=run();assert(args.includes('copy'));assert(!args.includes('-vf'));assert(!args.includes('-af'));
set('processing','encode');set('mode','custom');set('custom','-vf "scale=640:-2" -c:v libx264 -an');args=run();assert(args.includes('scale=640:-2'));assert(!args.includes('nlmeans'));
set('custom','-vf "oops');assert.throws(()=>run());set('custom','-i other.mp4');assert.throws(()=>run());
set('mode','visual');set('crop','custom');set('cropW','641');assert.throws(()=>run());set('cropW','640');
vm.runInContext("selected={name:'Family recording.mp4',size:100};sourceDuration=120",context);
set('target','native-hevc');args=run('nativeCommand()');assert(args.includes('hevc_videotoolbox'));assert(!args.includes('libx265'));assert(!args.includes('-crf'));assert(args.includes('Family recording.mp4'));assert(args.includes('hvc1'));
set('nativeLocationMode','bookmark');set('nativeBookmark','Family videos');
let shell=vm.runInContext('nativeShellCommand()',context);assert(shell.startsWith("jump 'Family videos' && ffmpeg"));
let links=vm.runInContext('handoffLinks(nativeShellCommand())',context);assert.equal(decodeURIComponent(links.shell.split('://')[1]),shell);
let shortcut=new URL(links.shortcut);assert.equal(shortcut.searchParams.get('text'),shell);assert.equal(shortcut.searchParams.get('name'),'Local Cut Export');
set('nativeBookmark','');assert.throws(()=>vm.runInContext('nativeShellCommand()',context));set('nativeBookmark','videos');
set('denoise','hqdn3d');assert.throws(()=>run('nativeCommand()'));set('denoise','combined');set('target','native-h264');args=run('nativeCommand()');assert(args.includes('h264_videotoolbox'));
set('outputName','Family recording.mp4');assert.throws(()=>run('nativeCommand()'));set('outputName','');
set('start','121');assert.throws(()=>run());
set('crop','16/9');set('start','0');set('duration','1');set('audioFadeOut','0');
const filters=vm.runInContext('videoFilters().join(",")',context),audioFilters=vm.runInContext('audioFilters().join(",")',context);
require('child_process').execFileSync('ffmpeg',['-hide_banner','-loglevel','error','-f','lavfi','-i','testsrc2=size=160x120:rate=5','-f','lavfi','-i','sine=frequency=440:sample_rate=48000','-vf',filters,'-af',audioFilters,'-t','0.4','-f','null','-'],{timeout:30000});
console.log('System FFmpeg accepted the generated crop/rotation/denoise/color/sharpen and audio filter chains. This does not verify the bundled WASM core.');
console.log('Passed: command generation, DOM references, crop, trim/test ranges, color, denoising, audio, HEVC, stream copy, custom quoting, and native VideoToolbox targets.');
'''
subprocess.run(['node', '-e', script, json.dumps(parser.nodes)], cwd=root, check=True)

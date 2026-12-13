"""Checks the plan-to-group lookup of selection_agent.js against fake engine lists.

The agent is a Frida script, so only its pure lookup helpers are extracted and run
under Node with a tiny fake memory model. Skipped when Node is not installed.
"""
from pathlib import Path
import json
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
AGENT = (ROOT / "selection_agent.js").read_text(encoding="utf-8")

HARNESS = r"""
const BASE = {v: 0x100000};
class Addr {
  constructor(v){this.v=v;}
  add(n){return new Addr(this.v+n);}
  sub(o){return new Addr(this.v-(o.v!==undefined?o.v:o));}
  equals(o){return this.v===o.v;}
  isNull(){return this.v===0;}
  readPointer(){return new Addr(mem.get(this.v)||0);}
  readU16(){return mem.get(this.v)||0;}
  readU32(){return mem.get(this.v)||0;}
}
BASE.add=n=>new Addr(BASE.v+n);
const mem=new Map();
const STATIC=0x65b0cc0, FRAME=0x65b08e0;
let next=0x2000000;
function node(kind,hashes){
  const addr=next;next+=0x1000;
  mem.set(addr,BASE.v+(kind==='static'?STATIC:FRAME));
  const spec=addr+0x800,array=addr+0x900;
  mem.set(addr+0x38,spec);mem.set(spec+0x40,hashes.length);mem.set(spec+0x38,array);
  hashes.forEach((h,i)=>mem.set(array+i*4,h));
  return addr;
}
function makeList(nodes){
  const list=next;next+=0x1000;
  nodes.forEach((n,i)=>mem.set(list+i*8,n));
  return {count:nodes.length,list:new Addr(list)};
}
function pointer(address){return address.readPointer();}
let why='';
%(helpers)s
const out=[];
%(cases)s
console.log(JSON.stringify(out));
"""

CASES = r"""
const frameA=node('frame',[111,222]), frameB=node('frame',[333]), stat=node('static',[]), other=node('static',[]);
// 1. authored group is valid: keep it.
let c=makeList([frameA,frameB,stat,other]);
out.push(resolveGroup(c,{kind:'static',group:3,hash:1}));
// 2. authored group is out of range after the list shrank: find the static node anyway.
c=makeList([frameA,stat]);
out.push(resolveGroup(c,{kind:'static',group:5,hash:1}));
// 3. no static node in this layout: report it.
why='';c=makeList([frameA,frameB]);
out.push(resolveGroup(c,{kind:'static',group:5,hash:1}));out.push(why);
// 4. frame plan is found by its hash even when its authored group holds another node.
c=makeList([stat,frameA,frameB]);
out.push(resolveGroup(c,{kind:'frame',group:0,hash:333}));
// 5. frame hash not present anywhere.
why='';c=makeList([stat,frameA,frameB]);
out.push(resolveGroup(c,{kind:'frame',group:1,hash:999}));out.push(why);
"""


def extract(name):
    match = re.search(r"^function %s\(.*?^}" % re.escape(name), AGENT, re.S | re.M)
    if not match:
        raise AssertionError("function %s not found in selection_agent.js" % name)
    return match.group(0)


@unittest.skipUnless(shutil.which("node"), "Node is not installed")
class ResolveGroupTests(unittest.TestCase):
    def run_cases(self):
        helpers = "\n".join(extract(name) for name in ("hasVariant", "resolveGroup"))
        script = HARNESS % {"helpers": helpers, "cases": CASES}
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "harness.js"
            path.write_text(script, encoding="utf-8")
            result = subprocess.run(["node", str(path)], capture_output=True, text=True, check=True)
        return json.loads(result.stdout)

    def test_group_is_resolved_from_the_live_list(self):
        out = self.run_cases()
        self.assertEqual(out[0], 3)
        self.assertEqual(out[1], 1)
        self.assertEqual(out[2], -1)
        self.assertIn("no static node", out[3])
        self.assertEqual(out[4], 2)
        self.assertEqual(out[5], -1)
        self.assertIn("matching frame node", out[6])


if __name__ == "__main__":
    unittest.main()

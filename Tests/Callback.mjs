// Check the exact bridge page. No browser, account or real OAuth tokens are used.
import {readFileSync as read} from "node:fs";
import {runInNewContext} from "node:vm";
import assert from "node:assert/strict";
const html=read(new URL("../Support/Web/snowflake/return.html",import.meta.url),"utf8");
const script=html.match(/<script>([\s\S]+?)<\/script>/)[1];
const state="a".repeat(42)+"_";
let count=0;
function redirect(search,protocol="https:",pathname="/snowflake/return.html"){
    let moved,clear,button;
    const history={replaceState(_,title,path){clear=path}};
    const location={protocol,pathname,search,replace(value){moved=value}};
    const document={
        createElement(tag){assert.equal(tag,"a");return{}},
        querySelector(id){assert.equal(id,"#status");return{replaceChildren(node){button=node.href}}}
    };
    runInNewContext(script,{URLSearchParams,document,location,history},{timeout:2000});
    assert.equal(clear,pathname);
    assert.equal(button,moved);
    count++;
    return moved;
}
const code="only+sample&example=with?symbol#";
const query="?"+new URLSearchParams({code,state,other:"ignored"});
const u=new URL(redirect(query));
assert.equal(u.protocol,"org.example.voltlane:");
assert.equal(u.host,"tesla");
assert.deepEqual([...u.searchParams],[["code",code],["state",state]]);
for(const q of ["",query+"&state="+state,query+"&code=x",query+"&error=denied","?state="+state,"?code=empty","?state="+state+"&code=","?state=x&code=x","?state="+state+"&code="+"s".repeat(4096)]){
    assert.equal(redirect(q),undefined);
}
assert.equal(redirect(query,"http:"),undefined);
assert.equal(redirect(query,"https:","/other"),undefined);
assert.ok(!/https?:\/\/|<iframe|<script\s+src=/i.test(html));
assert.match(html,/no-referrer/);
console.log("Anmelderückgabe lokal geprüft · "+count+" Fälle bestanden");

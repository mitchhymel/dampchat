(function dartProgram(){function copyProperties(a,b){var s=Object.keys(a)
for(var r=0;r<s.length;r++){var q=s[r]
b[q]=a[q]}}function mixinPropertiesHard(a,b){var s=Object.keys(a)
for(var r=0;r<s.length;r++){var q=s[r]
if(!b.hasOwnProperty(q)){b[q]=a[q]}}}function mixinPropertiesEasy(a,b){Object.assign(b,a)}var z=function(){var s=function(){}
s.prototype={p:{}}
var r=new s()
if(!(Object.getPrototypeOf(r)&&Object.getPrototypeOf(r).p===s.prototype.p))return false
try{if(typeof navigator!="undefined"&&typeof navigator.userAgent=="string"&&navigator.userAgent.indexOf("Chrome/")>=0)return true
if(typeof version=="function"&&version.length==0){var q=version()
if(/^\d+\.\d+\.\d+\.\d+$/.test(q))return true}}catch(p){}return false}()
function inherit(a,b){a.prototype.constructor=a
a.prototype["$i"+a.name]=a
if(b!=null){if(z){Object.setPrototypeOf(a.prototype,b.prototype)
return}var s=Object.create(b.prototype)
copyProperties(a.prototype,s)
a.prototype=s}}function inheritMany(a,b){for(var s=0;s<b.length;s++){inherit(b[s],a)}}function mixinEasy(a,b){mixinPropertiesEasy(b.prototype,a.prototype)
a.prototype.constructor=a}function mixinHard(a,b){mixinPropertiesHard(b.prototype,a.prototype)
a.prototype.constructor=a}function lazy(a,b,c,d){var s=a
a[b]=s
a[c]=function(){if(a[b]===s){a[b]=d()}a[c]=function(){return this[b]}
return a[b]}}function lazyFinal(a,b,c,d){var s=a
a[b]=s
a[c]=function(){if(a[b]===s){var r=d()
if(a[b]!==s){A.jq(b)}a[b]=r}var q=a[b]
a[c]=function(){return q}
return q}}function makeConstList(a,b){if(b!=null)A.I(a,b)
a.$flags=7
return a}function convertToFastObject(a){function t(){}t.prototype=a
new t()
return a}function convertAllToFastObject(a){for(var s=0;s<a.length;++s){convertToFastObject(a[s])}}var y=0
function instanceTearOffGetter(a,b){var s=null
return a?function(c){if(s===null)s=A.eH(b)
return new s(c,this)}:function(){if(s===null)s=A.eH(b)
return new s(this,null)}}function staticTearOffGetter(a){var s=null
return function(){if(s===null)s=A.eH(a).prototype
return s}}var x=0
function tearOffParameters(a,b,c,d,e,f,g,h,i,j){if(typeof h=="number"){h+=x}return{co:a,iS:b,iI:c,rC:d,dV:e,cs:f,fs:g,fT:h,aI:i||0,nDA:j}}function installStaticTearOff(a,b,c,d,e,f,g,h){var s=tearOffParameters(a,true,false,c,d,e,f,g,h,false)
var r=staticTearOffGetter(s)
a[b]=r}function installInstanceTearOff(a,b,c,d,e,f,g,h,i,j){c=!!c
var s=tearOffParameters(a,false,c,d,e,f,g,h,i,!!j)
var r=instanceTearOffGetter(c,s)
a[b]=r}function setOrUpdateInterceptorsByTag(a){var s=v.interceptorsByTag
if(!s){v.interceptorsByTag=a
return}copyProperties(a,s)}function setOrUpdateLeafTags(a){var s=v.leafTags
if(!s){v.leafTags=a
return}copyProperties(a,s)}function updateTypes(a){var s=v.types
var r=s.length
s.push.apply(s,a)
return r}function updateHolder(a,b){copyProperties(b,a)
return a}var hunkHelpers=function(){var s=function(a,b,c,d,e){return function(f,g,h,i){return installInstanceTearOff(f,g,a,b,c,d,[h],i,e,false)}},r=function(a,b,c,d){return function(e,f,g,h){return installStaticTearOff(e,f,a,b,c,[g],h,d)}}
return{inherit:inherit,inheritMany:inheritMany,mixin:mixinEasy,mixinHard:mixinHard,installStaticTearOff:installStaticTearOff,installInstanceTearOff:installInstanceTearOff,_instance_0u:s(0,0,null,["$0"],0),_instance_1u:s(0,1,null,["$1"],0),_instance_2u:s(0,2,null,["$2"],0),_instance_0i:s(1,0,null,["$0"],0),_instance_1i:s(1,1,null,["$1"],0),_instance_2i:s(1,2,null,["$2"],0),_static_0:r(0,null,["$0"],0),_static_1:r(1,null,["$1"],0),_static_2:r(2,null,["$2"],0),makeConstList:makeConstList,lazy:lazy,lazyFinal:lazyFinal,updateHolder:updateHolder,convertToFastObject:convertToFastObject,updateTypes:updateTypes,setOrUpdateInterceptorsByTag:setOrUpdateInterceptorsByTag,setOrUpdateLeafTags:setOrUpdateLeafTags}}()
function initializeDeferredHunk(a){x=v.types.length
a(hunkHelpers,v,w,$)}var J={
eM(a,b,c,d){return{i:a,p:b,e:c,x:d}},
dZ(a){var s,r,q,p,o,n="_$dart_js",m=a[v.dispatchPropertyName]
if(m==null)if($.eJ==null){A.jg()
m=a[v.dispatchPropertyName]}if(m!=null){s=m.p
if(!1===s)return m.i
if(!0===s)return a
r=Object.getPrototypeOf(a)
if(s===r)return m.i
if(m.e===r)throw A.c(A.fe("Return interceptor for "+A.b(s(a,m))))}q=a.constructor
if(q==null)p=null
else{o=$.dE
if(o==null)o=$.dE=A.dY(n)
p=q[o]}if(p!=null)return p
p=A.jl(a)
if(p!=null)return p
if(typeof a=="function")return B.O
s=Object.getPrototypeOf(a)
if(s==null)return B.C
if(s===Object.prototype)return B.C
if(typeof q=="function"){o=$.dE
if(o==null)o=$.dE=A.dY(n)
Object.defineProperty(q,o,{value:B.t,enumerable:false,writable:true,configurable:true})
return B.t}return B.t},
ho(a,b){if(a<0||a>4294967295)throw A.c(A.a1(a,0,4294967295,"length",null))
return J.hq(new Array(a),b)},
hp(a,b){if(a<0)throw A.c(A.Z("Length must be a non-negative integer: "+a,null))
return A.I(new Array(a),b.k("y<0>"))},
hq(a,b){var s=A.I(a,b.k("y<0>"))
s.$flags=1
return s},
az(a){if(typeof a=="number"){if(Math.floor(a)==a)return J.b9.prototype
return J.c_.prototype}if(typeof a=="string")return J.aF.prototype
if(a==null)return J.ba.prototype
if(typeof a=="boolean")return J.bZ.prototype
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.J.prototype
if(typeof a=="symbol")return J.am.prototype
if(typeof a=="bigint")return J.al.prototype
return a}if(a instanceof A.f)return a
return J.dZ(a)},
dV(a){if(typeof a=="string")return J.aF.prototype
if(a==null)return a
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.J.prototype
if(typeof a=="symbol")return J.am.prototype
if(typeof a=="bigint")return J.al.prototype
return a}if(a instanceof A.f)return a
return J.dZ(a)},
dW(a){if(a==null)return a
if(Array.isArray(a))return J.y.prototype
if(typeof a!="object"){if(typeof a=="function")return J.J.prototype
if(typeof a=="symbol")return J.am.prototype
if(typeof a=="bigint")return J.al.prototype
return a}if(a instanceof A.f)return a
return J.dZ(a)},
jb(a){if(typeof a=="number")return J.bb.prototype
if(a==null)return a
if(!(a instanceof A.f))return J.aO.prototype
return a},
dX(a){if(a==null)return a
if(typeof a!="object"){if(typeof a=="function")return J.J.prototype
if(typeof a=="symbol")return J.am.prototype
if(typeof a=="bigint")return J.al.prototype
return a}if(a instanceof A.f)return a
return J.dZ(a)},
eP(a,b){if(a==null)return b==null
if(typeof a!="object")return b!=null&&a===b
return J.az(a).E(a,b)},
eQ(a,b){if(typeof b==="number")if(Array.isArray(a)||typeof a=="string"||A.jj(a,a[v.dispatchPropertyName]))if(b>>>0===b&&b<a.length)return a[b]
return J.dV(a).i(a,b)},
eR(a,b,c){return J.dX(a).bK(a,b,c)},
b1(a,b){return J.dW(a).b_(a,b)},
en(a){return J.dX(a).b1(a)},
eS(a,b,c){return J.dX(a).a7(a,b,c)},
h9(a,b){return J.dW(a).U(a,b)},
eo(a){return J.dX(a).gG(a)},
cA(a){return J.az(a).gq(a)},
cB(a){return J.dW(a).gu(a)},
b2(a){return J.dV(a).gl(a)},
ep(a){return J.az(a).gp(a)},
ha(a,b,c){return J.dW(a).W(a,b,c)},
hb(a){return J.jb(a).ci(a)},
P(a){return J.az(a).j(a)},
m:function m(){},
bZ:function bZ(){},
ba:function ba(){},
v:function v(){},
a6:function a6(){},
ce:function ce(){},
aO:function aO(){},
J:function J(){},
al:function al(){},
am:function am(){},
y:function y(a){this.$ti=a},
bY:function bY(){},
cZ:function cZ(a){this.$ti=a},
bQ:function bQ(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
bb:function bb(){},
b9:function b9(){},
c_:function c_(){},
aF:function aF(){}},A={es:function es(){},
hr(a){return new A.bd("Field '"+a+"' has not been initialized.")},
fc(a,b){a=a+b&536870911
a=a+((a&524287)<<10)&536870911
return a^a>>>6},
hK(a){a=a+((a&67108863)<<3)&536870911
a^=a>>>11
return a+((a&16383)<<15)&536870911},
eG(a,b,c){return a},
eK(a){var s,r
for(s=$.ax.length,r=0;r<s;++r)if(a===$.ax[r])return!0
return!1},
ht(a,b,c,d){if(t.V.b(a))return new A.b5(a,b,c.k("@<0>").A(d).k("b5<1,2>"))
return new A.a_(a,b,c.k("@<0>").A(d).k("a_<1,2>"))},
bx:function bx(a){this.a=0
this.b=a},
bd:function bd(a){this.a=a},
d6:function d6(){},
i:function i(){},
a8:function a8(){},
aG:function aG(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
a_:function a_(a,b,c){this.a=a
this.b=b
this.$ti=c},
b5:function b5(a,b,c){this.a=a
this.b=b
this.$ti=c},
c4:function c4(a,b,c){var _=this
_.a=null
_.b=a
_.c=b
_.$ti=c},
a0:function a0(a,b,c){this.a=a
this.b=b
this.$ti=c},
aq:function aq(a,b,c){this.a=a
this.b=b
this.$ti=c},
cl:function cl(a,b){this.a=a
this.b=b},
b8:function b8(){},
fT(a){var s=A.fS(a)
if(s!=null)return s
return"minified:"+a},
jj(a,b){var s
if(b!=null){s=b.x
if(s!=null)return s}return t.E.b(a)},
b(a){var s
if(typeof a=="string")return a
if(typeof a=="number"){if(a!==0)return""+a}else if(!0===a)return"true"
else if(!1===a)return"false"
else if(a==null)return"null"
s=J.P(a)
return s},
bo(a){var s,r=$.f5
if(r==null)r=$.f5=Symbol("identityHashCode")
s=a[r]
if(s==null){s=Math.random()*0x3fffffff|0
a[r]=s}return s},
cf(a){var s,r,q,p
if(a instanceof A.f)return A.N(A.aZ(a),null)
s=J.az(a)
if(s===B.N||s===B.P||t.o.b(a)){r=B.v(a)
if(r!=="Object"&&r!=="")return r
q=a.constructor
if(typeof q=="function"){p=q.name
if(typeof p=="string"&&p!=="Object"&&p!=="")return p}}return A.N(A.aZ(a),null)},
hE(a){var s,r,q
if(typeof a=="number"||A.dP(a))return J.P(a)
if(typeof a=="string")return JSON.stringify(a)
if(a instanceof A.ai)return a.j(0)
s=$.h8()
for(r=0;r<1;++r){q=s[r].ck(a)
if(q!=null)return q}return"Instance of '"+A.cf(a)+"'"},
hF(a,b,c){var s,r,q,p
if(c<=500&&b===0&&c===a.length)return String.fromCharCode.apply(null,a)
for(s=b,r="";s<c;s=q){q=s+500
p=q<c?q:c
r+=String.fromCharCode.apply(null,a.subarray(s,p))}return r},
L(a){if(a.date===void 0)a.date=new Date(a.a)
return a.date},
hD(a){return a.c?A.L(a).getUTCFullYear()+0:A.L(a).getFullYear()+0},
hB(a){return a.c?A.L(a).getUTCMonth()+1:A.L(a).getMonth()+1},
hx(a){return a.c?A.L(a).getUTCDate()+0:A.L(a).getDate()+0},
hy(a){return a.c?A.L(a).getUTCHours()+0:A.L(a).getHours()+0},
hA(a){return a.c?A.L(a).getUTCMinutes()+0:A.L(a).getMinutes()+0},
hC(a){return a.c?A.L(a).getUTCSeconds()+0:A.L(a).getSeconds()+0},
hz(a){return a.c?A.L(a).getUTCMilliseconds()+0:A.L(a).getMilliseconds()+0},
hw(a){var s=a.$thrownJsError
if(s==null)return null
return A.ae(s)},
f6(a,b){var s
if(a.$thrownJsError==null){s=new Error()
A.A(a,s)
a.$thrownJsError=s
s.stack=b.j(0)}},
eI(a,b){var s,r="index"
if(!A.fy(b))return new A.V(!0,b,r,null)
s=J.b2(a)
if(b<0||b>=s)return A.eZ(b,s,a,r)
return A.hG(b,r)},
j8(a,b,c){if(a<0||a>c)return A.a1(a,0,c,"start",null)
if(b!=null)if(b<a||b>c)return A.a1(b,a,c,"end",null)
return new A.V(!0,b,"end",null)},
c(a){return A.A(a,new Error())},
A(a,b){var s
if(a==null)a=new A.a2()
b.dartException=a
s=A.jr
if("defineProperty" in Object){Object.defineProperty(b,"message",{get:s})
b.name=""}else b.toString=s
return b},
jr(){return J.P(this.dartException)},
O(a,b){throw A.A(a,b==null?new Error():b)},
Y(a,b,c){var s
if(b==null)b=0
if(c==null)c=0
s=Error()
A.O(A.iq(a,b,c),s)},
iq(a,b,c){var s,r,q,p,o,n,m,l,k
if(typeof b=="string")s=b
else{r="[]=;add;removeWhere;retainWhere;removeRange;setRange;setInt8;setInt16;setInt32;setUint8;setUint16;setUint32;setFloat32;setFloat64".split(";")
q=r.length
p=b
if(p>q){c=p/q|0
p%=q}s=r[p]}o=typeof c=="string"?c:"modify;remove from;add to".split(";")[c]
n=t.j.b(a)?"list":"ByteData"
m=a.$flags|0
l="a "
if((m&4)!==0)k="constant "
else if((m&2)!==0){k="unmodifiable "
l="an "}else k=(m&1)!==0?"fixed-length ":""
return new A.br("'"+s+"': Cannot "+o+" "+l+k+n)},
b0(a){throw A.c(A.aC(a))},
a3(a){var s,r,q,p,o,n
a=A.jp(a.replace(String({}),"$receiver$"))
s=a.match(/\\\$[a-zA-Z]+\\\$/g)
if(s==null)s=A.I([],t.s)
r=s.indexOf("\\$arguments\\$")
q=s.indexOf("\\$argumentsExpr\\$")
p=s.indexOf("\\$expr\\$")
o=s.indexOf("\\$method\\$")
n=s.indexOf("\\$receiver\\$")
return new A.dd(a.replace(new RegExp("\\\\\\$arguments\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$argumentsExpr\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$expr\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$method\\\\\\$","g"),"((?:x|[^x])*)").replace(new RegExp("\\\\\\$receiver\\\\\\$","g"),"((?:x|[^x])*)"),r,q,p,o,n)},
de(a){return function($expr$){var $argumentsExpr$="$arguments$"
try{$expr$.$method$($argumentsExpr$)}catch(s){return s.message}}(a)},
fd(a){return function($expr$){try{$expr$.$method$}catch(s){return s.message}}(a)},
et(a,b){var s=b==null,r=s?null:b.method
return new A.c0(a,r,s?null:b.receiver)},
H(a){if(a==null)return new A.d5(a)
if(a instanceof A.b7)return A.af(a,a.a)
if(typeof a!=="object")return a
if("dartException" in a)return A.af(a,a.dartException)
return A.j_(a)},
af(a,b){if(t.C.b(b))if(b.$thrownJsError==null)b.$thrownJsError=a
return b},
j_(a){var s,r,q,p,o,n,m,l,k,j,i,h,g
if(!("message" in a))return a
s=a.message
if("number" in a&&typeof a.number=="number"){r=a.number
q=r&65535
if((B.f.a6(r,16)&8191)===10)switch(q){case 438:return A.af(a,A.et(A.b(s)+" (Error "+q+")",null))
case 445:case 5007:A.b(s)
return A.af(a,new A.bn())}}if(a instanceof TypeError){p=$.fV()
o=$.fW()
n=$.fX()
m=$.fY()
l=$.h0()
k=$.h1()
j=$.h_()
$.fZ()
i=$.h3()
h=$.h2()
g=p.B(s)
if(g!=null)return A.af(a,A.et(s,g))
else{g=o.B(s)
if(g!=null){g.method="call"
return A.af(a,A.et(s,g))}else if(n.B(s)!=null||m.B(s)!=null||l.B(s)!=null||k.B(s)!=null||j.B(s)!=null||m.B(s)!=null||i.B(s)!=null||h.B(s)!=null)return A.af(a,new A.bn())}return A.af(a,new A.ck(typeof s=="string"?s:""))}if(a instanceof RangeError){if(typeof s=="string"&&s.indexOf("call stack")!==-1)return new A.bq()
s=function(b){try{return String(b)}catch(f){}return null}(a)
return A.af(a,new A.V(!1,null,null,typeof s=="string"?s.replace(/^RangeError:\s*/,""):s))}if(typeof InternalError=="function"&&a instanceof InternalError)if(typeof s=="string"&&s==="too much recursion")return new A.bq()
return a},
ae(a){var s
if(a instanceof A.b7)return a.b
if(a==null)return new A.bF(a)
s=a.$cachedTrace
if(s!=null)return s
s=new A.bF(a)
if(typeof a==="object")a.$cachedTrace=s
return s},
eg(a){if(a==null)return J.cA(a)
if(typeof a=="object")return A.bo(a)
return J.cA(a)},
j9(a,b){var s,r,q,p=a.length
for(s=0;s<p;s=q){r=s+1
q=r+1
b.t(0,a[s],a[r])}return b},
iA(a,b,c,d,e,f){switch(b){case 0:return a.$0()
case 1:return a.$1(c)
case 2:return a.$2(c,d)
case 3:return a.$3(c,d,e)
case 4:return a.$4(c,d,e,f)}throw A.c(A.X("Unsupported number of arguments for wrapped closure"))},
bP(a,b){var s=a.$identity
if(!!s)return s
s=A.j6(a,b)
a.$identity=s
return s},
j6(a,b){var s
switch(b){case 0:s=a.$0
break
case 1:s=a.$1
break
case 2:s=a.$2
break
case 3:s=a.$3
break
case 4:s=a.$4
break
default:s=null}if(s!=null)return s.bind(a)
return function(c,d,e){return function(f,g,h,i){return e(c,d,f,g,h,i)}}(a,b,A.iA)},
hi(a2){var s,r,q,p,o,n,m,l,k,j,i=a2.co,h=a2.iS,g=a2.iI,f=a2.nDA,e=a2.aI,d=a2.fs,c=a2.cs,b=d[0],a=c[0],a0=i[b],a1=a2.fT
a1.toString
s=h?Object.create(new A.d9().constructor.prototype):Object.create(new A.b3(null,null).constructor.prototype)
s.$initialize=s.constructor
r=h?function static_tear_off(){this.$initialize()}:function tear_off(a3,a4){this.$initialize(a3,a4)}
s.constructor=r
r.prototype=s
s.$_name=b
s.$_target=a0
q=!h
if(q)p=A.eX(b,a0,g,f)
else{s.$static_name=b
p=a0}s.$S=A.he(a1,h,g)
s[a]=p
for(o=p,n=1;n<d.length;++n){m=d[n]
if(typeof m=="string"){l=i[m]
k=m
m=l}else k=""
j=c[n]
if(j!=null){if(q)m=A.eX(k,m,g,f)
s[j]=m}if(n===e)o=m}s.$C=o
s.$R=a2.rC
s.$D=a2.dV
return r},
he(a,b,c){if(typeof a=="number")return a
if(typeof a=="string"){if(b)throw A.c("Cannot compute signature for static tearoff.")
return function(d,e){return function(){return e(this,d)}}(a,A.hc)}throw A.c("Error in functionType of tearoff")},
hf(a,b,c,d){var s=A.eW
switch(b?-1:a){case 0:return function(e,f){return function(){return f(this)[e]()}}(c,s)
case 1:return function(e,f){return function(g){return f(this)[e](g)}}(c,s)
case 2:return function(e,f){return function(g,h){return f(this)[e](g,h)}}(c,s)
case 3:return function(e,f){return function(g,h,i){return f(this)[e](g,h,i)}}(c,s)
case 4:return function(e,f){return function(g,h,i,j){return f(this)[e](g,h,i,j)}}(c,s)
case 5:return function(e,f){return function(g,h,i,j,k){return f(this)[e](g,h,i,j,k)}}(c,s)
default:return function(e,f){return function(){return e.apply(f(this),arguments)}}(d,s)}},
eX(a,b,c,d){if(c)return A.hh(a,b,d)
return A.hf(b.length,d,a,b)},
hg(a,b,c,d){var s=A.eW,r=A.hd
switch(b?-1:a){case 0:throw A.c(new A.cg("Intercepted function with no arguments."))
case 1:return function(e,f,g){return function(){return f(this)[e](g(this))}}(c,r,s)
case 2:return function(e,f,g){return function(h){return f(this)[e](g(this),h)}}(c,r,s)
case 3:return function(e,f,g){return function(h,i){return f(this)[e](g(this),h,i)}}(c,r,s)
case 4:return function(e,f,g){return function(h,i,j){return f(this)[e](g(this),h,i,j)}}(c,r,s)
case 5:return function(e,f,g){return function(h,i,j,k){return f(this)[e](g(this),h,i,j,k)}}(c,r,s)
case 6:return function(e,f,g){return function(h,i,j,k,l){return f(this)[e](g(this),h,i,j,k,l)}}(c,r,s)
default:return function(e,f,g){return function(){var q=[g(this)]
Array.prototype.push.apply(q,arguments)
return e.apply(f(this),q)}}(d,r,s)}},
hh(a,b,c){var s,r
if($.eU==null)$.eU=A.eT("interceptor")
if($.eV==null)$.eV=A.eT("receiver")
s=b.length
r=A.hg(s,c,a,b)
return r},
eH(a){return A.hi(a)},
hc(a,b){return A.dL(v.typeUniverse,A.aZ(a.a),b)},
eW(a){return a.a},
hd(a){return a.b},
eT(a){var s,r,q,p=new A.b3("receiver","interceptor"),o=Object.getOwnPropertyNames(p)
o.$flags=1
s=o
for(o=s.length,r=0;r<o;++r){q=s[r]
if(p[q]===a)return q}throw A.c(A.Z("Field name "+a+" not found.",null))},
dY(a){return v.getIsolateTag(a)},
jT(a,b,c){Object.defineProperty(a,b,{value:c,enumerable:false,writable:true,configurable:true})},
jl(a){var s,r,q,p,o,n=$.fM.$1(a),m=$.dT[n]
if(m!=null){Object.defineProperty(a,v.dispatchPropertyName,{value:m,enumerable:false,writable:true,configurable:true})
return m.i}s=$.e3[n]
if(s!=null)return s
r=v.interceptorsByTag[n]
if(r==null){q=$.fG.$2(a,n)
if(q!=null){m=$.dT[q]
if(m!=null){Object.defineProperty(a,v.dispatchPropertyName,{value:m,enumerable:false,writable:true,configurable:true})
return m.i}s=$.e3[q]
if(s!=null)return s
r=v.interceptorsByTag[q]
n=q}}if(r==null)return null
s=r.prototype
p=n[0]
if(p==="!"){m=A.ef(s)
$.dT[n]=m
Object.defineProperty(a,v.dispatchPropertyName,{value:m,enumerable:false,writable:true,configurable:true})
return m.i}if(p==="~"){$.e3[n]=s
return s}if(p==="-"){o=A.ef(s)
Object.defineProperty(Object.getPrototypeOf(a),v.dispatchPropertyName,{value:o,enumerable:false,writable:true,configurable:true})
return o.i}if(p==="+")return A.fP(a,s)
if(p==="*")throw A.c(A.fe(n))
if(v.leafTags[n]===true){o=A.ef(s)
Object.defineProperty(Object.getPrototypeOf(a),v.dispatchPropertyName,{value:o,enumerable:false,writable:true,configurable:true})
return o.i}else return A.fP(a,s)},
fP(a,b){var s=Object.getPrototypeOf(a)
Object.defineProperty(s,v.dispatchPropertyName,{value:J.eM(b,s,null,null),enumerable:false,writable:true,configurable:true})
return b},
ef(a){return J.eM(a,!1,null,!!a.$iK)},
jn(a,b,c){var s=b.prototype
if(v.leafTags[a]===true)return A.ef(s)
else return J.eM(s,c,null,null)},
jg(){if(!0===$.eJ)return
$.eJ=!0
A.jh()},
jh(){var s,r,q,p,o,n,m,l
$.dT=Object.create(null)
$.e3=Object.create(null)
A.jf()
s=v.interceptorsByTag
r=Object.getOwnPropertyNames(s)
if(typeof window!="undefined"){window
q=function(){}
for(p=0;p<r.length;++p){o=r[p]
n=$.fQ.$1(o)
if(n!=null){m=A.jn(o,s[o],n)
if(m!=null){Object.defineProperty(n,v.dispatchPropertyName,{value:m,enumerable:false,writable:true,configurable:true})
q.prototype=n}}}}for(p=0;p<r.length;++p){o=r[p]
if(/^[A-Za-z_]/.test(o)){l=s[o]
s["!"+o]=l
s["~"+o]=l
s["-"+o]=l
s["+"+o]=l
s["*"+o]=l}}},
jf(){var s,r,q,p,o,n,m=B.F()
m=A.aX(B.G,A.aX(B.H,A.aX(B.w,A.aX(B.w,A.aX(B.I,A.aX(B.J,A.aX(B.K(B.v),m)))))))
if(typeof dartNativeDispatchHooksTransformer!="undefined"){s=dartNativeDispatchHooksTransformer
if(typeof s=="function")s=[s]
if(Array.isArray(s))for(r=0;r<s.length;++r){q=s[r]
if(typeof q=="function")m=q(m)||m}}p=m.getTag
o=m.getUnknownTag
n=m.prototypeForTag
$.fM=new A.e0(p)
$.fG=new A.e1(o)
$.fQ=new A.e2(n)},
aX(a,b){return a(b)||b},
j7(a,b){var s=b.length,r=v.rttc[""+s+";"+a]
if(r==null)return null
if(s===0)return r
if(s===r.length)return r.apply(null,b)
return r(b)},
jp(a){if(/[[\]{}()*+?.\\^$|]/.test(a))return a.replace(/[[\]{}()*+?.\\^$|]/g,"\\$&")
return a},
bp:function bp(){},
dd:function dd(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f},
bn:function bn(){},
c0:function c0(a,b,c){this.a=a
this.b=b
this.c=c},
ck:function ck(a){this.a=a},
d5:function d5(a){this.a=a},
b7:function b7(a,b){this.a=a
this.b=b},
bF:function bF(a){this.a=a
this.b=null},
ai:function ai(){},
cF:function cF(){},
cG:function cG(){},
dc:function dc(){},
d9:function d9(){},
b3:function b3(a,b){this.a=a
this.b=b},
cg:function cg(a){this.a=a},
an:function an(a){var _=this
_.a=0
_.f=_.e=_.d=_.c=_.b=null
_.r=0
_.$ti=a},
d0:function d0(a,b){var _=this
_.a=a
_.b=b
_.d=_.c=null},
be:function be(a,b){this.a=a
this.$ti=b},
c3:function c3(a,b,c){var _=this
_.a=a
_.b=b
_.c=c
_.d=null},
e0:function e0(a){this.a=a},
e1:function e1(a){this.a=a},
e2:function e2(a){this.a=a},
ac(a){return a},
hu(a){return new DataView(new ArrayBuffer(a))},
f3(a){return new Uint8Array(a)},
G(a,b,c){return c==null?new Uint8Array(a,b):new Uint8Array(a,b,c)},
au(a,b,c){if(a>>>0!==a||a>=c)throw A.c(A.eI(b,a))},
io(a,b,c){var s
if(!(a>>>0!==a))if(b==null)s=a>c
else s=b>>>0!==b||a>b||b>c
else s=!0
if(s)throw A.c(A.j8(a,b,c))
if(b==null)return c
return b},
aK:function aK(){},
aJ:function aJ(){},
bk:function bk(){},
cx:function cx(a){this.a=a},
bh:function bh(){},
aL:function aL(){},
bi:function bi(){},
bj:function bj(){},
c5:function c5(){},
c6:function c6(){},
c7:function c7(){},
c8:function c8(){},
c9:function c9(){},
ca:function ca(){},
cb:function cb(){},
bl:function bl(){},
bm:function bm(){},
bB:function bB(){},
bC:function bC(){},
bD:function bD(){},
bE:function bE(){},
eu(a,b){var s=b.c
return s==null?b.c=A.bK(a,"R",[b.x]):s},
f9(a){var s=a.w
if(s===6||s===7)return A.f9(a.x)
return s===11||s===12},
hH(a){return a.as},
aY(a){return A.dK(v.typeUniverse,a,!1)},
aw(a1,a2,a3,a4){var s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0=a2.w
switch(a0){case 5:case 1:case 2:case 3:case 4:return a2
case 6:s=a2.x
r=A.aw(a1,s,a3,a4)
if(r===s)return a2
return A.fn(a1,r,!0)
case 7:s=a2.x
r=A.aw(a1,s,a3,a4)
if(r===s)return a2
return A.fm(a1,r,!0)
case 8:q=a2.y
p=A.aW(a1,q,a3,a4)
if(p===q)return a2
return A.bK(a1,a2.x,p)
case 9:o=a2.x
n=A.aw(a1,o,a3,a4)
m=a2.y
l=A.aW(a1,m,a3,a4)
if(n===o&&l===m)return a2
return A.ey(a1,n,l)
case 10:k=a2.x
j=a2.y
i=A.aW(a1,j,a3,a4)
if(i===j)return a2
return A.fo(a1,k,i)
case 11:h=a2.x
g=A.aw(a1,h,a3,a4)
f=a2.y
e=A.iX(a1,f,a3,a4)
if(g===h&&e===f)return a2
return A.fl(a1,g,e)
case 12:d=a2.y
a4+=d.length
c=A.aW(a1,d,a3,a4)
o=a2.x
n=A.aw(a1,o,a3,a4)
if(c===d&&n===o)return a2
return A.ez(a1,n,c,!0)
case 13:b=a2.x
if(b<a4)return a2
a=a3[b-a4]
if(a==null)return a2
return a
default:throw A.c(A.bS("Attempted to substitute unexpected RTI kind "+a0))}},
aW(a,b,c,d){var s,r,q,p,o=b.length,n=A.dM(o)
for(s=!1,r=0;r<o;++r){q=b[r]
p=A.aw(a,q,c,d)
if(p!==q)s=!0
n[r]=p}return s?n:b},
iY(a,b,c,d){var s,r,q,p,o,n,m=b.length,l=A.dM(m)
for(s=!1,r=0;r<m;r+=3){q=b[r]
p=b[r+1]
o=b[r+2]
n=A.aw(a,o,c,d)
if(n!==o)s=!0
l.splice(r,3,q,p,n)}return s?l:b},
iX(a,b,c,d){var s,r=b.a,q=A.aW(a,r,c,d),p=b.b,o=A.aW(a,p,c,d),n=b.c,m=A.iY(a,n,c,d)
if(q===r&&o===p&&m===n)return b
s=new A.cs()
s.a=q
s.b=o
s.c=m
return s},
I(a,b){a[v.arrayRti]=b
return a},
fI(a){var s=a.$S
if(s!=null){if(typeof s=="number")return A.jd(s)
return a.$S()}return null},
ji(a,b){var s
if(A.f9(b))if(a instanceof A.ai){s=A.fI(a)
if(s!=null)return s}return A.aZ(a)},
aZ(a){if(a instanceof A.f)return A.av(a)
if(Array.isArray(a))return A.aT(a)
return A.eC(J.az(a))},
aT(a){var s=a[v.arrayRti],r=t.r
if(s==null)return r
if(s.constructor!==r.constructor)return r
return s},
av(a){var s=a.$ti
return s!=null?s:A.eC(a)},
eC(a){var s=a.constructor,r=s.$ccache
if(r!=null)return r
return A.ix(a,s)},
ix(a,b){var s=a instanceof A.ai?Object.getPrototypeOf(Object.getPrototypeOf(a)).constructor:b,r=A.ia(v.typeUniverse,s.name)
b.$ccache=r
return r},
jd(a){var s,r=v.types,q=r[a]
if(typeof q=="string"){s=A.dK(v.typeUniverse,q,!1)
r[a]=s
return s}return q},
jc(a){return A.ad(A.av(a))},
iW(a){var s=a instanceof A.ai?A.fI(a):null
if(s!=null)return s
if(t.R.b(a))return J.ep(a).a
if(Array.isArray(a))return A.aT(a)
return A.aZ(a)},
ad(a){var s=a.r
return s==null?a.r=new A.dJ(a):s},
T(a){return A.ad(A.dK(v.typeUniverse,a,!1))},
iw(a){var s=this
s.b=A.iU(s)
return s.b(a)},
iU(a){var s,r,q,p
if(a===t.K)return A.iG
if(A.aA(a))return A.iK
s=a.w
if(s===6)return A.iu
if(s===1)return A.fA
if(s===7)return A.iB
r=A.iT(a)
if(r!=null)return r
if(s===8){q=a.x
if(a.y.every(A.aA)){a.f="$i"+q
if(q==="q")return A.iE
if(a===t.m)return A.iD
return A.iJ}}else if(s===10){p=A.j7(a.x,a.y)
return p==null?A.fA:p}return A.is},
iT(a){if(a.w===8){if(a===t.S)return A.fy
if(a===t.i||a===t.n)return A.iF
if(a===t.N)return A.iI
if(a===t.y)return A.dP}return null},
iv(a){var s=this,r=A.ir
if(A.aA(s))r=A.ij
else if(s===t.K)r=A.ab
else if(A.b_(s)){r=A.it
if(s===t.a3)r=A.ie
else if(s===t.T)r=A.eB
else if(s===t.cG)r=A.ic
else if(s===t.ae)r=A.ii
else if(s===t.dd)r=A.id
else if(s===t.b1)r=A.ig}else if(s===t.S)r=A.aU
else if(s===t.N)r=A.k
else if(s===t.y)r=A.eA
else if(s===t.n)r=A.ih
else if(s===t.i)r=A.fs
else if(s===t.m)r=A.bM
s.a=r
return s.a(a)},
is(a){var s=this
if(a==null)return A.b_(s)
return A.jk(v.typeUniverse,A.ji(a,s),s)},
iu(a){if(a==null)return!0
return this.x.b(a)},
iJ(a){var s,r=this
if(a==null)return A.b_(r)
s=r.f
if(a instanceof A.f)return!!a[s]
return!!J.az(a)[s]},
iE(a){var s,r=this
if(a==null)return A.b_(r)
if(typeof a!="object")return!1
if(Array.isArray(a))return!0
s=r.f
if(a instanceof A.f)return!!a[s]
return!!J.az(a)[s]},
iD(a){var s=this
if(a==null)return!1
if(typeof a=="object"){if(a instanceof A.f)return!!a[s.f]
return!0}if(typeof a=="function")return!0
return!1},
fz(a){if(typeof a=="object"){if(a instanceof A.f)return t.m.b(a)
return!0}if(typeof a=="function")return!0
return!1},
ir(a){var s=this
if(a==null){if(A.b_(s))return a}else if(s.b(a))return a
throw A.A(A.ft(a,s),new Error())},
it(a){var s=this
if(a==null||s.b(a))return a
throw A.A(A.ft(a,s),new Error())},
ft(a,b){return new A.bI("TypeError: "+A.fg(a,A.N(b,null)))},
fg(a,b){return A.cJ(a)+": type '"+A.N(A.iW(a),null)+"' is not a subtype of type '"+b+"'"},
S(a,b){return new A.bI("TypeError: "+A.fg(a,b))},
iB(a){var s=this
return s.x.b(a)||A.eu(v.typeUniverse,s).b(a)},
iG(a){return a!=null},
ab(a){if(a!=null)return a
throw A.A(A.S(a,"Object"),new Error())},
iK(a){return!0},
ij(a){return a},
fA(a){return!1},
dP(a){return!0===a||!1===a},
eA(a){if(!0===a)return!0
if(!1===a)return!1
throw A.A(A.S(a,"bool"),new Error())},
ic(a){if(!0===a)return!0
if(!1===a)return!1
if(a==null)return a
throw A.A(A.S(a,"bool?"),new Error())},
fs(a){if(typeof a=="number")return a
throw A.A(A.S(a,"double"),new Error())},
id(a){if(typeof a=="number")return a
if(a==null)return a
throw A.A(A.S(a,"double?"),new Error())},
fy(a){return typeof a=="number"&&Math.floor(a)===a},
aU(a){if(typeof a=="number"&&Math.floor(a)===a)return a
throw A.A(A.S(a,"int"),new Error())},
ie(a){if(typeof a=="number"&&Math.floor(a)===a)return a
if(a==null)return a
throw A.A(A.S(a,"int?"),new Error())},
iF(a){return typeof a=="number"},
ih(a){if(typeof a=="number")return a
throw A.A(A.S(a,"num"),new Error())},
ii(a){if(typeof a=="number")return a
if(a==null)return a
throw A.A(A.S(a,"num?"),new Error())},
iI(a){return typeof a=="string"},
k(a){if(typeof a=="string")return a
throw A.A(A.S(a,"String"),new Error())},
eB(a){if(typeof a=="string")return a
if(a==null)return a
throw A.A(A.S(a,"String?"),new Error())},
bM(a){if(A.fz(a))return a
throw A.A(A.S(a,"JSObject"),new Error())},
ig(a){if(a==null)return a
if(A.fz(a))return a
throw A.A(A.S(a,"JSObject?"),new Error())},
fD(a,b){var s,r,q
for(s="",r="",q=0;q<a.length;++q,r=", ")s+=r+A.N(a[q],b)
return s},
iP(a,b){var s,r,q,p,o,n,m=a.x,l=a.y
if(""===m)return"("+A.fD(l,b)+")"
s=l.length
r=m.split(",")
q=r.length-s
for(p="(",o="",n=0;n<s;++n,o=", "){p+=o
if(q===0)p+="{"
p+=A.N(l[n],b)
if(q>=0)p+=" "+r[q];++q}return p+"})"},
fu(a1,a2,a3){var s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a=", ",a0=null
if(a3!=null){s=a3.length
if(a2==null)a2=A.I([],t.s)
else a0=a2.length
r=a2.length
for(q=s;q>0;--q)a2.push("T"+(r+q))
for(p=t.X,o="<",n="",q=0;q<s;++q,n=a){o=o+n+a2[a2.length-1-q]
m=a3[q]
l=m.w
if(!(l===2||l===3||l===4||l===5||m===p))o+=" extends "+A.N(m,a2)}o+=">"}else o=""
p=a1.x
k=a1.y
j=k.a
i=j.length
h=k.b
g=h.length
f=k.c
e=f.length
d=A.N(p,a2)
for(c="",b="",q=0;q<i;++q,b=a)c+=b+A.N(j[q],a2)
if(g>0){c+=b+"["
for(b="",q=0;q<g;++q,b=a)c+=b+A.N(h[q],a2)
c+="]"}if(e>0){c+=b+"{"
for(b="",q=0;q<e;q+=3,b=a){c+=b
if(f[q+1])c+="required "
c+=A.N(f[q+2],a2)+" "+f[q]}c+="}"}if(a0!=null){a2.toString
a2.length=a0}return o+"("+c+") => "+d},
N(a,b){var s,r,q,p,o,n,m=a.w
if(m===5)return"erased"
if(m===2)return"dynamic"
if(m===3)return"void"
if(m===1)return"Never"
if(m===4)return"any"
if(m===6){s=a.x
r=A.N(s,b)
q=s.w
return(q===11||q===12?"("+r+")":r)+"?"}if(m===7)return"FutureOr<"+A.N(a.x,b)+">"
if(m===8){p=A.iZ(a.x)
o=a.y
return o.length>0?p+("<"+A.fD(o,b)+">"):p}if(m===10)return A.iP(a,b)
if(m===11)return A.fu(a,b,null)
if(m===12)return A.fu(a.x,b,a.y)
if(m===13){n=a.x
return b[b.length-1-n]}return"?"},
iZ(a){var s=A.fS(a)
if(s!=null)return s
return"minified:"+a},
ib(a,b){var s=a.tR[b]
while(typeof s=="string")s=a.tR[s]
return s},
ia(a,b){var s,r,q,p,o,n=a.eT,m=n[b]
if(m==null)return A.dK(a,b,!1)
else if(typeof m=="number"){s=m
r=A.bL(a,5,"#")
q=A.dM(s)
for(p=0;p<s;++p)q[p]=r
o=A.bK(a,b,q)
n[b]=o
return o}else return m},
i8(a,b){return A.fq(a.tR,b)},
i7(a,b){return A.fq(a.eT,b)},
dK(a,b,c){var s,r=a.eC,q=r.get(b)
if(q!=null)return q
s=A.fp(a,null,b,!1)
r.set(b,s)
return s},
dL(a,b,c){var s,r,q=b.z
if(q==null)q=b.z=new Map()
s=q.get(c)
if(s!=null)return s
r=A.fp(a,b,c,!0)
q.set(c,r)
return r},
i9(a,b,c){var s,r,q,p=b.Q
if(p==null)p=b.Q=new Map()
s=c.as
r=p.get(s)
if(r!=null)return r
q=A.ey(a,b,c.w===9?c.y:[c])
p.set(s,q)
return q},
fp(a,b,c,d){return A.i_(A.hU(a,b,c,d))},
aa(a,b){b.a=A.iv
b.b=A.iw
return b},
bL(a,b,c){var s,r,q=a.eC.get(c)
if(q!=null)return q
s=new A.U(null,null)
s.w=b
s.as=c
r=A.aa(a,s)
a.eC.set(c,r)
return r},
fn(a,b,c){var s,r=b.as+"?",q=a.eC.get(r)
if(q!=null)return q
s=A.i5(a,b,r,c)
a.eC.set(r,s)
return s},
i5(a,b,c,d){var s,r,q
if(d){s=b.w
r=!0
if(!A.aA(b))if(!(b===t.P||b===t.u))if(s!==6)r=s===7&&A.b_(b.x)
if(r)return b
else if(s===1)return t.P}q=new A.U(null,null)
q.w=6
q.x=b
q.as=c
return A.aa(a,q)},
fm(a,b,c){var s,r=b.as+"/",q=a.eC.get(r)
if(q!=null)return q
s=A.i3(a,b,r,c)
a.eC.set(r,s)
return s},
i3(a,b,c,d){var s,r
if(d){s=b.w
if(A.aA(b)||b===t.K)return b
else if(s===1)return A.bK(a,"R",[b])
else if(b===t.P||b===t.u)return t.bc}r=new A.U(null,null)
r.w=7
r.x=b
r.as=c
return A.aa(a,r)},
i6(a,b){var s,r,q=""+b+"^",p=a.eC.get(q)
if(p!=null)return p
s=new A.U(null,null)
s.w=13
s.x=b
s.as=q
r=A.aa(a,s)
a.eC.set(q,r)
return r},
bJ(a){var s,r,q,p=a.length
for(s="",r="",q=0;q<p;++q,r=",")s+=r+a[q].as
return s},
i2(a){var s,r,q,p,o,n=a.length
for(s="",r="",q=0;q<n;q+=3,r=","){p=a[q]
o=a[q+1]?"!":":"
s+=r+p+o+a[q+2].as}return s},
bK(a,b,c){var s,r,q,p=b
if(c.length>0)p+="<"+A.bJ(c)+">"
s=a.eC.get(p)
if(s!=null)return s
r=new A.U(null,null)
r.w=8
r.x=b
r.y=c
if(c.length>0)r.c=c[0]
r.as=p
q=A.aa(a,r)
a.eC.set(p,q)
return q},
ey(a,b,c){var s,r,q,p,o,n
if(b.w===9){s=b.x
r=b.y.concat(c)}else{r=c
s=b}q=s.as+(";<"+A.bJ(r)+">")
p=a.eC.get(q)
if(p!=null)return p
o=new A.U(null,null)
o.w=9
o.x=s
o.y=r
o.as=q
n=A.aa(a,o)
a.eC.set(q,n)
return n},
fo(a,b,c){var s,r,q="+"+(b+"("+A.bJ(c)+")"),p=a.eC.get(q)
if(p!=null)return p
s=new A.U(null,null)
s.w=10
s.x=b
s.y=c
s.as=q
r=A.aa(a,s)
a.eC.set(q,r)
return r},
fl(a,b,c){var s,r,q,p,o,n=b.as,m=c.a,l=m.length,k=c.b,j=k.length,i=c.c,h=i.length,g="("+A.bJ(m)
if(j>0){s=l>0?",":""
g+=s+"["+A.bJ(k)+"]"}if(h>0){s=l>0?",":""
g+=s+"{"+A.i2(i)+"}"}r=n+(g+")")
q=a.eC.get(r)
if(q!=null)return q
p=new A.U(null,null)
p.w=11
p.x=b
p.y=c
p.as=r
o=A.aa(a,p)
a.eC.set(r,o)
return o},
ez(a,b,c,d){var s,r=b.as+("<"+A.bJ(c)+">"),q=a.eC.get(r)
if(q!=null)return q
s=A.i4(a,b,c,r,d)
a.eC.set(r,s)
return s},
i4(a,b,c,d,e){var s,r,q,p,o,n,m,l
if(e){s=c.length
r=A.dM(s)
for(q=0,p=0;p<s;++p){o=c[p]
if(o.w===1){r[p]=o;++q}}if(q>0){n=A.aw(a,b,r,0)
m=A.aW(a,c,r,0)
return A.ez(a,n,m,c!==m)}}l=new A.U(null,null)
l.w=12
l.x=b
l.y=c
l.as=d
return A.aa(a,l)},
hU(a,b,c,d){return{u:a,e:b,r:c,s:[],p:0,n:d}},
i_(a){var s,r,q,p,o,n,m,l=a.r,k=a.s
for(s=l.length,r=0;r<s;){q=l.charCodeAt(r)
if(q>=48&&q<=57)r=A.hW(r+1,q,l,k)
else if((((q|32)>>>0)-97&65535)<26||q===95||q===36||q===124)r=A.fj(a,r,l,k,!1)
else if(q===46)r=A.fj(a,r,l,k,!0)
else{++r
switch(q){case 44:break
case 58:k.push(!1)
break
case 33:k.push(!0)
break
case 59:k.push(A.at(a.u,a.e,k.pop()))
break
case 94:k.push(A.i6(a.u,k.pop()))
break
case 35:k.push(A.bL(a.u,5,"#"))
break
case 64:k.push(A.bL(a.u,2,"@"))
break
case 126:k.push(A.bL(a.u,3,"~"))
break
case 60:k.push(a.p)
a.p=k.length
break
case 62:A.hY(a,k)
break
case 38:A.hX(a,k)
break
case 63:p=a.u
k.push(A.fn(p,A.at(p,a.e,k.pop()),a.n))
break
case 47:p=a.u
k.push(A.fm(p,A.at(p,a.e,k.pop()),a.n))
break
case 40:k.push(-3)
k.push(a.p)
a.p=k.length
break
case 41:A.hV(a,k)
break
case 91:k.push(a.p)
a.p=k.length
break
case 93:o=k.splice(a.p)
A.fk(a.u,a.e,o)
a.p=k.pop()
k.push(o)
k.push(-1)
break
case 123:k.push(a.p)
a.p=k.length
break
case 125:o=k.splice(a.p)
A.i0(a.u,a.e,o)
a.p=k.pop()
k.push(o)
k.push(-2)
break
case 43:n=l.indexOf("(",r)
k.push(l.substring(r,n))
k.push(-4)
k.push(a.p)
a.p=k.length
r=n+1
break
default:throw"Bad character "+q}}}m=k.pop()
return A.at(a.u,a.e,m)},
hW(a,b,c,d){var s,r,q=b-48
for(s=c.length;a<s;++a){r=c.charCodeAt(a)
if(!(r>=48&&r<=57))break
q=q*10+(r-48)}d.push(q)
return a},
fj(a,b,c,d,e){var s,r,q,p,o,n,m=b+1
for(s=c.length;m<s;++m){r=c.charCodeAt(m)
if(r===46){if(e)break
e=!0}else{if(!((((r|32)>>>0)-97&65535)<26||r===95||r===36||r===124))q=r>=48&&r<=57
else q=!0
if(!q)break}}p=c.substring(b,m)
if(e){s=a.u
o=a.e
if(o.w===9)o=o.x
n=A.ib(s,o.x)[p]
if(n==null)A.O('No "'+p+'" in "'+A.hH(o)+'"')
d.push(A.dL(s,o,n))}else d.push(p)
return m},
hY(a,b){var s,r=a.u,q=A.fi(a,b),p=b.pop()
if(typeof p=="string")b.push(A.bK(r,p,q))
else{s=A.at(r,a.e,p)
switch(s.w){case 11:b.push(A.ez(r,s,q,a.n))
break
default:b.push(A.ey(r,s,q))
break}}},
hV(a,b){var s,r,q,p=a.u,o=b.pop(),n=null,m=null
if(typeof o=="number")switch(o){case-1:n=b.pop()
break
case-2:m=b.pop()
break
default:b.push(o)
break}else b.push(o)
s=A.fi(a,b)
o=b.pop()
switch(o){case-3:o=b.pop()
if(n==null)n=p.sEA
if(m==null)m=p.sEA
r=A.at(p,a.e,o)
q=new A.cs()
q.a=s
q.b=n
q.c=m
b.push(A.fl(p,r,q))
return
case-4:b.push(A.fo(p,b.pop(),s))
return
default:throw A.c(A.bS("Unexpected state under `()`: "+A.b(o)))}},
hX(a,b){var s=b.pop()
if(0===s){b.push(A.bL(a.u,1,"0&"))
return}if(1===s){b.push(A.bL(a.u,4,"1&"))
return}throw A.c(A.bS("Unexpected extended operation "+A.b(s)))},
fi(a,b){var s=b.splice(a.p)
A.fk(a.u,a.e,s)
a.p=b.pop()
return s},
at(a,b,c){if(typeof c=="string")return A.bK(a,c,a.sEA)
else if(typeof c=="number"){b.toString
return A.hZ(a,b,c)}else return c},
fk(a,b,c){var s,r=c.length
for(s=0;s<r;++s)c[s]=A.at(a,b,c[s])},
i0(a,b,c){var s,r=c.length
for(s=2;s<r;s+=3)c[s]=A.at(a,b,c[s])},
hZ(a,b,c){var s,r,q=b.w
if(q===9){if(c===0)return b.x
s=b.y
r=s.length
if(c<=r)return s[c-1]
c-=r
b=b.x
q=b.w}else if(c===0)return b
if(q!==8)throw A.c(A.bS("Indexed base must be an interface type"))
s=b.y
if(c<=s.length)return s[c-1]
throw A.c(A.bS("Bad index "+c+" for "+b.j(0)))},
jk(a,b,c){var s,r=b.d
if(r==null)r=b.d=new Map()
s=r.get(c)
if(s==null){s=A.z(a,b,null,c,null)
r.set(c,s)}return s},
z(a,b,c,d,e){var s,r,q,p,o,n,m,l,k,j,i
if(b===d)return!0
if(A.aA(d))return!0
s=b.w
if(s===4)return!0
if(A.aA(b))return!1
if(b.w===1)return!0
r=s===13
if(r)if(A.z(a,c[b.x],c,d,e))return!0
q=d.w
p=t.P
if(b===p||b===t.u){if(q===7)return A.z(a,b,c,d.x,e)
return d===p||d===t.u||q===6}if(d===t.K){if(s===7)return A.z(a,b.x,c,d,e)
return s!==6}if(s===7){if(!A.z(a,b.x,c,d,e))return!1
return A.z(a,A.eu(a,b),c,d,e)}if(s===6)return A.z(a,p,c,d,e)&&A.z(a,b.x,c,d,e)
if(q===7){if(A.z(a,b,c,d.x,e))return!0
return A.z(a,b,c,A.eu(a,d),e)}if(q===6)return A.z(a,b,c,p,e)||A.z(a,b,c,d.x,e)
if(r)return!1
p=s!==11
if((!p||s===12)&&d===t.Z)return!0
o=s===10
if(o&&d===t.M)return!0
if(q===12){if(b===t.g)return!0
if(s!==12)return!1
n=b.y
m=d.y
l=n.length
if(l!==m.length)return!1
c=c==null?n:n.concat(c)
e=e==null?m:m.concat(e)
for(k=0;k<l;++k){j=n[k]
i=m[k]
if(!A.z(a,j,c,i,e)||!A.z(a,i,e,j,c))return!1}return A.fx(a,b.x,c,d.x,e)}if(q===11){if(b===t.g)return!0
if(p)return!1
return A.fx(a,b,c,d,e)}if(s===8){if(q!==8)return!1
return A.iC(a,b,c,d,e)}if(o&&q===10)return A.iH(a,b,c,d,e)
return!1},
fx(a3,a4,a5,a6,a7){var s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2
if(!A.z(a3,a4.x,a5,a6.x,a7))return!1
s=a4.y
r=a6.y
q=s.a
p=r.a
o=q.length
n=p.length
if(o>n)return!1
m=n-o
l=s.b
k=r.b
j=l.length
i=k.length
if(o+j<n+i)return!1
for(h=0;h<o;++h){g=q[h]
if(!A.z(a3,p[h],a7,g,a5))return!1}for(h=0;h<m;++h){g=l[h]
if(!A.z(a3,p[o+h],a7,g,a5))return!1}for(h=0;h<i;++h){g=l[m+h]
if(!A.z(a3,k[h],a7,g,a5))return!1}f=s.c
e=r.c
d=f.length
c=e.length
for(b=0,a=0;a<c;a+=3){a0=e[a]
for(;;){if(b>=d)return!1
a1=f[b]
b+=3
if(a0<a1)return!1
a2=f[b-2]
if(a1<a0){if(a2)return!1
continue}g=e[a+1]
if(a2&&!g)return!1
g=f[b-1]
if(!A.z(a3,e[a+2],a7,g,a5))return!1
break}}while(b<d){if(f[b+1])return!1
b+=3}return!0},
iC(a,b,c,d,e){var s,r,q,p,o,n=b.x,m=d.x
while(n!==m){s=a.tR[n]
if(s==null)return!1
if(typeof s=="string"){n=s
continue}r=s[m]
if(r==null)return!1
q=r.length
p=q>0?new Array(q):v.typeUniverse.sEA
for(o=0;o<q;++o)p[o]=A.dL(a,b,r[o])
return A.fr(a,p,null,c,d.y,e)}return A.fr(a,b.y,null,c,d.y,e)},
fr(a,b,c,d,e,f){var s,r=b.length
for(s=0;s<r;++s)if(!A.z(a,b[s],d,e[s],f))return!1
return!0},
iH(a,b,c,d,e){var s,r=b.y,q=d.y,p=r.length
if(p!==q.length)return!1
if(b.x!==d.x)return!1
for(s=0;s<p;++s)if(!A.z(a,r[s],c,q[s],e))return!1
return!0},
b_(a){var s=a.w,r=!0
if(!(a===t.P||a===t.u))if(!A.aA(a))if(s!==6)r=s===7&&A.b_(a.x)
return r},
aA(a){var s=a.w
return s===2||s===3||s===4||s===5||a===t.X},
fq(a,b){var s,r,q=Object.keys(b),p=q.length
for(s=0;s<p;++s){r=q[s]
a[r]=b[r]}},
dM(a){return a>0?new Array(a):v.typeUniverse.sEA},
U:function U(a,b){var _=this
_.a=a
_.b=b
_.r=_.f=_.d=_.c=null
_.w=0
_.as=_.Q=_.z=_.y=_.x=null},
cs:function cs(){this.c=this.b=this.a=null},
dJ:function dJ(a){this.a=a},
cr:function cr(){},
bI:function bI(a){this.a=a},
hL(){var s,r,q
if(self.scheduleImmediate!=null)return A.j0()
if(self.MutationObserver!=null&&self.document!=null){s={}
r=self.document.createElement("div")
q=self.document.createElement("span")
s.a=null
new self.MutationObserver(A.bP(new A.dl(s),1)).observe(r,{childList:true})
return new A.dk(s,r,q)}else if(self.setImmediate!=null)return A.j1()
return A.j2()},
hM(a){self.scheduleImmediate(A.bP(new A.dm(a),0))},
hN(a){self.setImmediate(A.bP(new A.dn(a),0))},
hO(a){A.i1(0,a)},
i1(a,b){var s=new A.dH()
s.bl(a,b)
return s},
E(a){return new A.cm(new A.x($.o,a.k("x<0>")),a.k("cm<0>"))},
D(a,b){a.$2(0,null)
b.b=!0
return b.a},
l(a,b){A.ik(a,b)},
C(a,b){b.aw(a)},
B(a,b){b.az(A.H(a),A.ae(a))},
ik(a,b){var s,r,q=new A.dN(b),p=new A.dO(b)
if(a instanceof A.x)a.aZ(q,p,t.z)
else{s=t.z
if(a instanceof A.x)a.ac(q,p,s)
else{r=new A.x($.o,t.aY)
r.a=8
r.c=a
r.aZ(q,p,s)}}},
F(a){var s=function(b,c){return function(d,e){while(true){try{b(d,e)
break}catch(q){e=q
d=c}}}}(a,1),r=$.o
return r.au(r,new A.dR(s))},
cC(a){var s
if(t.C.b(a)){s=a.gN()
if(s!=null)return s}return B.n},
iy(a,b){var s=$.o
if(s===B.k)return null
s.bu(s,a,b)
return null},
iz(a,b){if($.o!==B.k)A.iy(a,b)
if(b==null)if(t.C.b(a)){b=a.gN()
if(b==null){A.f6(a,B.n)
b=B.n}}else b=B.n
else if(t.C.b(a))A.f6(a,b)
return new A.Q(a,b)},
ev(a,b,c){var s,r,q,p,o={},n=o.a=a
while(s=n.a,(s&4)!==0){n=n.c
o.a=n}if(n===b){s=A.fa()
b.ah(new A.Q(new A.V(!0,n,null,"Cannot complete a future with itself"),s))
return}r=b.a&1
s=n.a=s|r
if((s&24)===0){q=b.c
b.a=b.a&1|4
b.c=n
n.aX(q)
return}if(!c)if(b.c==null)n=(s&16)===0||r!==0
else n=!1
else n=!0
if(n){q=b.P()
b.a_(o.a)
A.as(b,q)
return}b.a^=2
p=b.b
p.R(p,new A.dw(o,b))},
as(a,b){var s,r,q,p,o,n,m,l,k,j,i,h={},g=h.a=a
for(;;){s={}
r=g.a
q=(r&16)===0
p=!q
if(b==null){if(p&&(r&1)===0){r=g.c
g=g.b
g.O(g,r.a,r.b)}return}s.a=b
o=b.a
for(g=b;o!=null;g=o,o=n){g.a=null
A.as(h.a,g)
s.a=o
n=o.a}m=h.a.c
s.b=p
s.c=m
if(q){r=g.c
r=(r&1)!==0||(r&15)===8}else r=!0
if(r){l=g.b.b
k=$.o
if(k!==l)$.o=l
else k=null
g=g.c
if((g&15)===8)new A.dA(s,h,p).$0()
else if(q){if((g&1)!==0)new A.dz(s,m).$0()}else if((g&2)!==0)new A.dy(h,s).$0()
if(k!=null)$.o=k
g=s.c
if(g instanceof A.x){r=s.a.$ti
r=r.k("R<2>").b(g)||!r.y[1].b(g)}else r=!1
if(r){j=s.a.b
if((g.a&24)!==0){i=j.c
j.c=null
b=j.a3(i)
j.a=g.a&30|j.a&1
j.c=g.c
h.a=g
continue}else A.ev(g,j,!0)
return}}j=s.a.b
i=j.c
j.c=null
b=j.a3(i)
g=s.b
r=s.c
if(!g){j.a=8
j.c=r}else{j.a=j.a&1|16
j.c=r}h.a=j
g=j}},
iQ(a,b){if(t.Q.b(a))return b.au(b,a)
if(t.v.b(a))return b.a2(b,a)
throw A.c(A.eq(a,"onError",u.c))},
iM(){var s,r
for(s=$.aV;s!=null;s=$.aV){$.bO=null
r=s.b
$.aV=r
if(r==null)$.bN=null
s.a.$0()}},
iV(){$.eD=!0
try{A.iM()}finally{$.bO=null
$.eD=!1
if($.aV!=null)$.eO().$1(A.fH())}},
fF(a){var s=new A.cn(a),r=$.bN
if(r==null){$.aV=$.bN=s
if(!$.eD)$.eO().$1(A.fH())}else $.bN=r.b=s},
iS(a){var s,r,q,p=$.aV
if(p==null){A.fF(a)
$.bO=$.bN
return}s=new A.cn(a)
r=$.bO
if(r==null){s.b=p
$.aV=$.bO=s}else{q=r.b
s.b=q
$.bO=r.b=s
if(q==null)$.bN=s}},
fR(a){var s=$.o
if(B.k===s){A.eE(B.k,a)
return}A.eE(s,s.a1(s,a))
return},
jB(a){A.eG(a,"stream",t.K)
return new A.cv()},
fE(a){return},
hT(a,b){if(b==null)b=A.j4()
if(t.aD.b(b))return a.au(a,b)
if(t.bo.b(b))return a.a2(a,b)
throw A.c(A.Z("handleError callback must take either an Object (the error), or both an Object (the error) and a StackTrace.",null))},
iO(a,b){var s=$.o
s.O(s,a,b)},
iN(){},
iR(a,b){A.iS(new A.dQ(a,b))},
eE(a,b){if(B.k!==a)b=a.bQ(b,t.H)
A.fF(b)},
dl:function dl(a){this.a=a},
dk:function dk(a,b,c){this.a=a
this.b=b
this.c=c},
dm:function dm(a){this.a=a},
dn:function dn(a){this.a=a},
dH:function dH(){},
dI:function dI(a,b){this.a=a
this.b=b},
cm:function cm(a,b){this.a=a
this.b=!1
this.$ti=b},
dN:function dN(a){this.a=a},
dO:function dO(a){this.a=a},
dR:function dR(a){this.a=a},
Q:function Q(a,b){this.a=a
this.b=b},
aP:function aP(a,b){this.a=a
this.$ti=b},
bu:function bu(a,b,c,d){var _=this
_.ay=0
_.CW=_.ch=null
_.w=a
_.a=b
_.d=c
_.e=d
_.r=null},
aQ:function aQ(){},
bH:function bH(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.e=_.d=null
_.$ti=c},
dG:function dG(a,b){this.a=a
this.b=b},
co:function co(){},
bt:function bt(a,b){this.a=a
this.$ti=b},
aR:function aR(a,b,c,d,e){var _=this
_.a=null
_.b=a
_.c=b
_.d=c
_.e=d
_.$ti=e},
x:function x(a,b){var _=this
_.a=0
_.b=a
_.c=null
_.$ti=b},
dt:function dt(a,b){this.a=a
this.b=b},
dx:function dx(a,b){this.a=a
this.b=b},
dw:function dw(a,b){this.a=a
this.b=b},
dv:function dv(a,b){this.a=a
this.b=b},
du:function du(a,b){this.a=a
this.b=b},
dA:function dA(a,b,c){this.a=a
this.b=b
this.c=c},
dB:function dB(a,b){this.a=a
this.b=b},
dC:function dC(a){this.a=a},
dz:function dz(a,b){this.a=a
this.b=b},
dy:function dy(a,b){this.a=a
this.b=b},
cn:function cn(a){this.a=a
this.b=null},
aN:function aN(){},
da:function da(a,b){this.a=a
this.b=b},
db:function db(a,b){this.a=a
this.b=b},
bv:function bv(){},
bw:function bw(){},
ar:function ar(){},
bG:function bG(){},
cq:function cq(){},
cp:function cp(a){this.b=a
this.a=null},
cu:function cu(){this.a=0
this.c=this.b=null},
dF:function dF(a,b){this.a=a
this.b=b},
by:function by(a){this.a=1
this.b=a
this.c=null},
cv:function cv(){},
di:function di(){},
dj:function dj(a,b,c){this.a=a
this.b=b
this.c=c},
dQ:function dQ(a,b){this.a=a
this.b=b},
fh(a,b){var s=a[b]
return s===a?null:s},
ex(a,b,c){if(c==null)a[b]=a
else a[b]=c},
ew(){var s=Object.create(null)
A.ex(s,"<non-identifier-key>",s)
delete s["<non-identifier-key>"]
return s},
h(a,b,c){return A.j9(a,new A.an(b.k("@<0>").A(c).k("an<1,2>")))},
bf(a,b){return new A.an(a.k("@<0>").A(b).k("an<1,2>"))},
f2(a){var s,r
if(A.eK(a))return"{...}"
s=new A.ch("")
try{r={}
$.ax.push(a)
s.a+="{"
r.a=!0
a.aB(0,new A.d3(r,s))
s.a+="}"}finally{$.ax.pop()}r=s.a
return r.charCodeAt(0)==0?r:r},
bz:function bz(){},
aS:function aS(a){var _=this
_.a=0
_.e=_.d=_.c=_.b=null
_.$ti=a},
bA:function bA(a,b){this.a=a
this.$ti=b},
ct:function ct(a,b,c){var _=this
_.a=a
_.b=b
_.c=0
_.d=null
_.$ti=c},
u:function u(){},
ao:function ao(){},
d3:function d3(a,b){this.a=a
this.b=b},
hS(a,b,c,d,e,f,g,h){var s,r,q,p,o,n,m=h>>>2,l=3-(h&3)
for(s=f.$flags|0,r=c,q=0;r<d;++r){p=b[r]
q|=p
m=(m<<8|p)&16777215;--l
if(l===0){o=g+1
s&2&&A.Y(f)
f[g]=a.charCodeAt(m>>>18&63)
g=o+1
f[o]=a.charCodeAt(m>>>12&63)
o=g+1
f[g]=a.charCodeAt(m>>>6&63)
g=o+1
f[o]=a.charCodeAt(m&63)
m=0
l=3}}if(q>=0&&q<=255){if(l<3){o=g+1
n=o+1
if(3-l===1){s&2&&A.Y(f)
f[g]=a.charCodeAt(m>>>2&63)
f[o]=a.charCodeAt(m<<4&63)
f[n]=61
f[n+1]=61}else{s&2&&A.Y(f)
f[g]=a.charCodeAt(m>>>10&63)
f[o]=a.charCodeAt(m>>>4&63)
f[n]=a.charCodeAt(m<<2&63)
f[n+1]=61}return 0}return(m<<2|3-l)>>>0}for(r=c;r<d;){p=b[r]
if(p>255)break;++r}throw A.c(A.eq(b,"Not a byte value at index "+r+": 0x"+B.f.cj(b[r],16),null))},
hR(a,b,c,d,e,f){var s,r,q,p,o,n,m,l="Invalid encoding before padding",k="Invalid character",j=B.f.a6(f,2),i=f&3,h=$.h5()
for(s=d.$flags|0,r=b,q=0;r<c;++r){p=a.charCodeAt(r)
q|=p
o=h[p&127]
if(o>=0){j=(j<<6|o)&16777215
i=i+1&3
if(i===0){n=e+1
s&2&&A.Y(d)
d[e]=j>>>16&255
e=n+1
d[n]=j>>>8&255
n=e+1
d[e]=j&255
e=n
j=0}continue}else if(o===-1&&i>1){if(q>127)break
if(i===3){if((j&3)!==0)throw A.c(A.aE(l,a,r))
s&2&&A.Y(d)
d[e]=j>>>10
d[e+1]=j>>>2}else{if((j&15)!==0)throw A.c(A.aE(l,a,r))
s&2&&A.Y(d)
d[e]=j>>>4}m=(3-i)*3
if(p===37)m+=2
return A.ff(a,r+1,c,-m-1)}throw A.c(A.aE(k,a,r))}if(q>=0&&q<=127)return(j<<2|i)>>>0
for(r=b;r<c;++r)if(a.charCodeAt(r)>127)break
throw A.c(A.aE(k,a,r))},
hP(a,b,c,d){var s=A.hQ(a,b,c),r=(d&3)+(s-b),q=B.f.a6(r,2)*3,p=r&3
if(p!==0&&s<c)q+=p-1
if(q>0)return new Uint8Array(q)
return $.h4()},
hQ(a,b,c){var s,r=c,q=r,p=0
for(;;){if(!(q>b&&p<2))break
A:{--q
s=a.charCodeAt(q)
if(s===61){++p
r=q
break A}if((s|32)===100){if(q===b)break;--q
s=a.charCodeAt(q)}if(s===51){if(q===b)break;--q
s=a.charCodeAt(q)}if(s===37){++p
r=q
break A}break}}return r},
ff(a,b,c,d){var s,r
if(b===c)return d
s=-d-1
while(s>0){r=a.charCodeAt(b)
if(s===3){if(r===61){s-=3;++b
break}if(r===37){--s;++b
if(b===c)break
r=a.charCodeAt(b)}else break}if((s>3?s-3:s)===2){if(r!==51)break;++b;--s
if(b===c)break
r=a.charCodeAt(b)}if((r|32)!==100)break;++b;--s
if(b===c)break}if(b!==c)throw A.c(A.aE("Invalid padding character",a,b))
return-s-1},
cE:function cE(){},
dq:function dq(a){this.a=0
this.b=a},
cD:function cD(){},
dp:function dp(){this.a=0},
bU:function bU(){},
hk(a,b){a=A.A(a,new Error())
a.stack=b.j(0)
throw a},
f0(a,b,c,d){var s,r=c?J.hp(a,d):J.ho(a,d)
if(a!==0&&b!=null)for(s=0;s<r.length;++s)r[s]=b
return r},
f_(a,b){var s,r=A.I([],b.k("y<0>"))
for(s=J.cB(a);s.n();)r.push(s.gm())
return r},
hI(a){var s
A.f7(0,"start")
s=A.hJ(a,0,null)
return s},
hJ(a,b,c){var s=a.length
if(b>=s)return""
return A.hF(a,b,s)},
fb(a,b,c){var s=J.cB(b)
if(!s.n())return a
if(c.length===0){do a+=A.b(s.gm())
while(s.n())}else{a+=A.b(s.gm())
while(s.n())a=a+c+A.b(s.gm())}return a},
fa(){return A.ae(new Error())},
hj(a){var s=Math.abs(a),r=a<0?"-":""
if(s>=1000)return""+a
if(s>=100)return r+"0"+s
if(s>=10)return r+"00"+s
return r+"000"+s},
eY(a){if(a>=100)return""+a
if(a>=10)return"0"+a
return"00"+a},
bW(a){if(a>=10)return""+a
return"0"+a},
cJ(a){if(typeof a=="number"||A.dP(a)||a==null)return J.P(a)
if(typeof a=="string")return JSON.stringify(a)
return A.hE(a)},
hl(a,b){A.eG(a,"error",t.K)
A.eG(b,"stackTrace",t.l)
A.hk(a,b)},
bS(a){return new A.bR(a)},
Z(a,b){return new A.V(!1,null,b,a)},
eq(a,b,c){return new A.V(!0,a,b,c)},
hG(a,b){return new A.aM(null,null,!0,a,b,"Value not in range")},
a1(a,b,c,d,e){return new A.aM(b,c,!0,a,d,"Invalid value")},
f8(a,b,c){if(0>a||a>c)throw A.c(A.a1(a,0,c,"start",null))
if(b!=null){if(a>b||b>c)throw A.c(A.a1(b,a,c,"end",null))
return b}return c},
f7(a,b){if(a<0)throw A.c(A.a1(a,0,null,b,null))
return a},
eZ(a,b,c,d){return new A.bX(b,!0,a,d,"Index out of range")},
bs(a){return new A.br(a)},
fe(a){return new A.cj(a)},
d8(a){return new A.ap(a)},
aC(a){return new A.bT(a)},
X(a){return new A.ds(a)},
aE(a,b,c){return new A.cM(a,b,c)},
hn(a,b,c){var s,r
if(A.eK(a)){if(b==="("&&c===")")return"(...)"
return b+"..."+c}s=A.I([],t.s)
$.ax.push(a)
try{A.iL(a,s)}finally{$.ax.pop()}r=A.fb(b,s,", ")+c
return r.charCodeAt(0)==0?r:r},
cY(a,b,c){var s,r
if(A.eK(a))return b+"..."+c
s=new A.ch(b)
$.ax.push(a)
try{r=s
r.a=A.fb(r.a,a,", ")}finally{$.ax.pop()}s.a+=c
r=s.a
return r.charCodeAt(0)==0?r:r},
iL(a,b){var s,r,q,p,o,n,m,l=a.gu(a),k=0,j=0
for(;;){if(!(k<80||j<3))break
if(!l.n())return
s=A.b(l.gm())
b.push(s)
k+=s.length+2;++j}if(!l.n()){if(j<=5)return
r=b.pop()
q=b.pop()}else{p=l.gm();++j
if(!l.n()){if(j<=4){b.push(A.b(p))
return}r=A.b(p)
q=b.pop()
k+=r.length+2}else{o=l.gm();++j
for(;l.n();p=o,o=n){n=l.gm();++j
if(j>100){for(;;){if(!(k>75&&j>3))break
k-=b.pop().length+2;--j}b.push("...")
return}}q=A.b(p)
r=A.b(o)
k+=r.length+q.length+4}}if(j>b.length+2){k+=5
m="..."}else m=null
for(;;){if(!(k>80&&b.length>3))break
k-=b.pop().length+2
if(m==null){k+=5
m="..."}}if(m!=null)b.push(m)
b.push(q)
b.push(r)},
hv(a,b){var s=B.f.gq(a)
b=B.f.gq(b)
b=A.hK(A.fc(A.fc($.h6(),s),b))
return b},
bV:function bV(a,b,c){this.a=a
this.b=b
this.c=c},
dr:function dr(){},
t:function t(){},
bR:function bR(a){this.a=a},
a2:function a2(){},
V:function V(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
aM:function aM(a,b,c,d,e,f){var _=this
_.e=a
_.f=b
_.a=c
_.b=d
_.c=e
_.d=f},
bX:function bX(a,b,c,d,e){var _=this
_.f=a
_.a=b
_.b=c
_.c=d
_.d=e},
br:function br(a){this.a=a},
cj:function cj(a){this.a=a},
ap:function ap(a){this.a=a},
bT:function bT(a){this.a=a},
cc:function cc(){},
bq:function bq(){},
ds:function ds(a){this.a=a},
cM:function cM(a,b,c){this.a=a
this.b=b
this.c=c},
d:function d(){},
w:function w(){},
f:function f(){},
cw:function cw(){},
ch:function ch(a){this.a=a},
ip(a,b){var s,r,q
if(t.b.b(a))return a
s=t.g.a(v.G.Error)
r=A.b(a)
r=A.j5(s,["Wrapped Dart error thrown from converted Future. See 'error'and 'stack' properties.\n"+r])
if(t.e.b(a))A.O("Attempting to box non-Dart object.")
q={}
q[$.h7()]=a
r.error=q
r.stack=b.j(0)
return r},
hm(a){return new v.G.Promise(A.fw(new A.cU(a)))},
d4:function d4(a){this.a=a},
cU:function cU(a){this.a=a},
cS:function cS(a){this.a=a},
cT:function cT(a){this.a=a},
fv(a){var s
if(typeof a=="function")throw A.c(A.Z("Attempting to rewrap a JS function.",null))
s=function(b,c){return function(d){return b(c,d,arguments.length)}}(A.il,a)
s[$.el()]=a
return s},
fw(a){var s
if(typeof a=="function")throw A.c(A.Z("Attempting to rewrap a JS function.",null))
s=function(b,c){return function(d,e){return b(c,d,e,arguments.length)}}(A.im,a)
s[$.el()]=a
return s},
il(a,b,c){if(c>=1)return a.$1(b)
return a.$0()},
im(a,b,c,d){if(d>=2)return a.$2(b,c)
if(d===1)return a.$1(b)
return a.$0()},
fC(a){return a==null||A.dP(a)||typeof a=="number"||typeof a=="string"||t.U.b(a)||t.p.b(a)||t.x.b(a)||t.O.b(a)||t.G.b(a)||t.k.b(a)||t.w.b(a)||t.B.b(a)||t.q.b(a)||t.J.b(a)||t.Y.b(a)},
e(a){if(A.fC(a))return a
return new A.e4(new A.aS(t.A)).$1(a)},
eF(a,b,c){return a[b].apply(a,c)},
j5(a,b){var s,r
if(b==null)return new a()
if(b instanceof Array)switch(b.length){case 0:return new a()
case 1:return new a(b[0])
case 2:return new a(b[0],b[1])
case 3:return new a(b[0],b[1],b[2])
case 4:return new a(b[0],b[1],b[2],b[3])}s=[null]
B.A.b0(s,b)
r=a.bind.apply(a,s)
String(r)
return new r()},
a5(a,b){var s=new A.x($.o,b.k("x<0>")),r=new A.bt(s,b.k("bt<0>"))
a.then(A.bP(new A.eh(r),1),A.bP(new A.ei(r),1))
return s},
fB(a){return a==null||typeof a==="boolean"||typeof a==="number"||typeof a==="string"||a instanceof Int8Array||a instanceof Uint8Array||a instanceof Uint8ClampedArray||a instanceof Int16Array||a instanceof Uint16Array||a instanceof Int32Array||a instanceof Uint32Array||a instanceof Float32Array||a instanceof Float64Array||a instanceof ArrayBuffer||a instanceof DataView},
fJ(a){if(A.fB(a))return a
return new A.dS(new A.aS(t.A)).$1(a)},
e4:function e4(a){this.a=a},
eh:function eh(a){this.a=a},
ei:function ei(a){this.a=a},
dS:function dS(a){this.a=a},
dD:function dD(a){this.a=a},
b6:function b6(a,b,c){this.a=a
this.b=b
this.c=c},
aD:function aD(a,b,c,d){var _=this
_.a=-1
_.b=a
_.c=b
_.d=c
_.f=d},
cH:function cH(a,b,c,d,e,f){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f},
cI:function cI(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
ja(a){var s,r,q,p,o=A.I([],t.t),n=a.length,m=n-2
for(s=0,r=0;r<m;s=r){for(;;){if(r<m)q=!(a[r]===0&&a[r+1]===0&&a[r+2]===1)
else q=!1
if(!q)break;++r}if(r>=m)r=n
p=r
for(;;){if(!(p>s&&a[p-1]===0))break;--p}if(s===0){if(p!==s)throw A.c(A.X("byte stream contains leading data"))}else o.push(s)
r+=3}return o},
W:function W(a,b){this.a=a
this.b=b},
cR:function cR(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
aj:function aj(a,b,c,d,e,f,g){var _=this
_.a=a
_.b=b
_.c=c
_.d=null
_.e=d
_.f=$
_.r=!1
_.w=e
_.x=0
_.y=f
_.z=g},
cQ:function cQ(a,b){this.a=a
this.b=b},
cP:function cP(){},
cN:function cN(a,b,c,d,e,f,g){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g},
cO:function cO(a,b,c,d){var _=this
_.a=a
_.b=b
_.c=c
_.d=d},
je(a){switch(a){case 0:return B.p
case 1:return B.Q
default:return B.p}},
f4(a,b,c){var s=new A.cd(a,c,b),r=a.f
if(r<=0||r>255)A.O(A.X("Invalid key ring size"))
s.b=A.f0(r,null,!1,t.I)
return s},
c1:function c1(a,b){this.a=a
this.b=b},
d_:function d_(a,b,c,d,e,f,g,h){var _=this
_.a=a
_.b=b
_.c=c
_.d=d
_.e=e
_.f=f
_.r=g
_.w=h},
c2:function c2(a,b,c,d){var _=this
_.a=a
_.c=b
_.d=c
_.e=null
_.f=d},
bc:function bc(a,b){this.a=a
this.b=b},
cd:function cd(a,b,c){var _=this
_.a=0
_.b=$
_.c=!1
_.d=a
_.e=b
_.f=c
_.r=0},
d7:function d7(){var _=this
_.a=0
_.b=null
_.d=_.c=0},
fN(a,b,c){var s,r,q=null,p=A.ak($.aB,new A.e_(b))
if(p==null){$.r().h(B.e,"creating new cryptor for "+a+", trackId "+b,q,q)
s=v.G.self
r=t.S
p=new A.aj(A.bf(r,r),a,b,c.F(a),B.l,s,new A.d7())
$.aB.push(p)}else if(a!==p.b){s=c.F(a)
if(p.w!==B.h){$.r().h(B.e,"setParticipantId: lastError != CryptorError.kOk, reset state to kNew",q,q)
p.w=B.l}p.b=a
p.e=s
p.z.ba()}return p},
fL(a,b,c){var s,r=A.ak($.eN,new A.dU(b))
if(r==null){$.r().h(B.e,"creating new cryptor for "+a+", dataCryptorId "+b,null,null)
s=v.G.self
r=new A.aD(a,b,c.F(a),s)
$.eN.push(r)}else if(a!==r.b){s=c.F(a)
r.b=a
r.d=s}return r},
js(a){var s=A.ak($.aB,new A.ej(a))
if(s!=null)s.b=null},
jt(a){var s=A.ak($.eN,new A.ek(a))
if(s!=null)s.b=null},
eL(){var s=0,r=A.E(t.H),q,p
var $async$eL=A.F(function(a,b){if(a===1)return A.B(b,r)
for(;;)switch(s){case 0:p=$.cy()
if(p.b!=null)A.O(A.bs('Please set "hierarchicalLoggingEnabled" to true if you want to change the level on a non-root logger.'))
J.eP(p.c,B.c)
p.c=B.c
p.aV().c6(new A.eb())
p=$.r()
p.h(B.e,"Worker created",null,null)
q=v.G
if("RTCTransformEvent" in q.self){p.h(B.e,"setup RTCTransformEvent event handler",null,null)
q.self.onrtctransform=A.fv(new A.ec())}q.self.onmessage=A.fv(new A.ed(new A.ee()))
return A.C(null,r)}})
return A.D($async$eL,r)},
e_:function e_(a){this.a=a},
dU:function dU(a){this.a=a},
ej:function ej(a){this.a=a},
ek:function ek(a){this.a=a},
eb:function eb(){},
ec:function ec(){},
ee:function ee(){},
e5:function e5(a){this.a=a},
e6:function e6(a){this.a=a},
e7:function e7(a){this.a=a},
e8:function e8(a){this.a=a},
e9:function e9(a){this.a=a},
ea:function ea(a){this.a=a},
ed:function ed(a){this.a=a},
a7:function a7(a,b){this.a=a
this.b=b},
aH:function aH(a,b,c){this.a=a
this.b=b
this.d=c},
d1(a){return $.hs.c8(a,new A.d2(a))},
aI:function aI(a,b,c){var _=this
_.a=a
_.b=b
_.c=null
_.d=c
_.f=null},
d2:function d2(a){this.a=a},
ah:function ah(a,b){this.a=a
this.b=b},
fS(a){return v.mangledGlobalNames[a]},
jo(a){if(typeof dartPrint=="function"){dartPrint(a)
return}if(typeof console=="object"&&typeof console.log!="undefined"){console.log(a)
return}if(typeof print=="function"){print(a)
return}throw"Unable to print message: "+String(a)},
jq(a){throw A.A(new A.bd("Field '"+a+"' has been assigned during initialization."),new Error())},
ag(){throw A.A(A.hr(""),new Error())},
ak(a,b){var s,r,q
for(s=a.length,r=0;r<a.length;a.length===s||(0,A.b0)(a),++r){q=a[r]
if(b.$1(q))return q}return null},
fK(a,b){switch(a){case"HKDF":return A.h(["name","HKDF","salt",b,"hash","SHA-256","info",new Uint8Array(128)],t.N,t.z)
case"PBKDF2":return A.h(["name","PBKDF2","salt",b,"hash","SHA-256","iterations",1e5],t.N,t.z)
default:throw A.c(A.X("algorithm "+a+" is currently unsupported"))}},
jm(){return A.eL()}},B={}
var w=[A,J,B]
var $={}
A.es.prototype={}
J.m.prototype={
E(a,b){return a===b},
gq(a){return A.bo(a)},
j(a){return"Instance of '"+A.cf(a)+"'"},
gp(a){return A.ad(A.eC(this))}}
J.bZ.prototype={
j(a){return String(a)},
gq(a){return a?519018:218159},
gp(a){return A.ad(t.y)},
$in:1}
J.ba.prototype={
E(a,b){return null==b},
j(a){return"null"},
gq(a){return 0},
$in:1,
$iw:1}
J.v.prototype={$ij:1}
J.a6.prototype={
gq(a){return 0},
gp(a){return B.Y},
j(a){return String(a)}}
J.ce.prototype={}
J.aO.prototype={}
J.J.prototype={
j(a){var s=a[$.fU()]
if(s==null)s=a[$.el()]
if(s==null)return this.bi(a)
return"JavaScript function for "+J.P(s)}}
J.al.prototype={
gq(a){return 0},
j(a){return String(a)}}
J.am.prototype={
gq(a){return 0},
j(a){return String(a)}}
J.y.prototype={
b0(a,b){var s
a.$flags&1&&A.Y(a,"addAll",2)
if(Array.isArray(b)){this.bm(a,b)
return}for(s=J.cB(b);s.n();)a.push(s.gm())},
bm(a,b){var s,r=b.length
if(r===0)return
if(a===b)throw A.c(A.aC(a))
for(s=0;s<r;++s)a.push(b[s])},
W(a,b,c){return new A.a0(a,b,A.aT(a).k("@<1>").A(c).k("a0<1,2>"))},
U(a,b){return a[b]},
j(a){return A.cY(a,"[","]")},
gu(a){return new J.bQ(a,a.length,A.aT(a).k("bQ<1>"))},
gq(a){return A.bo(a)},
gl(a){return a.length},
i(a,b){if(!(b>=0&&b<a.length))throw A.c(A.eI(a,b))
return a[b]},
gp(a){return A.ad(A.aT(a))},
$ii:1,
$id:1,
$iq:1}
J.bY.prototype={
ck(a){var s,r,q
if(!Array.isArray(a))return null
s=a.$flags|0
if((s&4)!==0)r="const, "
else if((s&2)!==0)r="unmodifiable, "
else r=(s&1)!==0?"fixed, ":""
q="Instance of '"+A.cf(a)+"'"
if(r==="")return q
return q+" ("+r+"length: "+a.length+")"}}
J.cZ.prototype={}
J.bQ.prototype={
gm(){var s=this.d
return s==null?this.$ti.c.a(s):s},
n(){var s,r=this,q=r.a,p=q.length
if(r.b!==p)throw A.c(A.b0(q))
s=r.c
if(s>=p){r.d=null
return!1}r.d=q[s]
r.c=s+1
return!0}}
J.bb.prototype={
ci(a){var s
if(a>=-2147483648&&a<=2147483647)return a|0
if(isFinite(a)){s=a<0?Math.ceil(a):Math.floor(a)
return s+0}throw A.c(A.bs(""+a+".toInt()"))},
cj(a,b){var s,r,q,p
if(b<2||b>36)throw A.c(A.a1(b,2,36,"radix",null))
s=a.toString(b)
if(s.charCodeAt(s.length-1)!==41)return s
r=/^([\da-z]+)(?:\.([\da-z]+))?\(e\+(\d+)\)$/.exec(s)
if(r==null)A.O(A.bs("Unexpected toString result: "+s))
s=r[1]
q=+r[3]
p=r[2]
if(p!=null){s+=p
q-=p.length}return s+B.i.aH("0",q)},
j(a){if(a===0&&1/a<0)return"-0.0"
else return""+a},
gq(a){var s,r,q,p,o=a|0
if(a===o)return o&536870911
s=Math.abs(a)
r=Math.log(s)/0.6931471805599453|0
q=Math.pow(2,r)
p=s<1?s/q:q/s
return((p*9007199254740992|0)+(p*3542243181176521|0))*599197+r*1259&536870911},
ad(a,b){var s=a%b
if(s===0)return 0
if(s>0)return s
return s+b},
bN(a,b){return(a|0)===a?a/b|0:this.bO(a,b)},
bO(a,b){var s=a/b
if(s>=-2147483648&&s<=2147483647)return s|0
if(s>0){if(s!==1/0)return Math.floor(s)}else if(s>-1/0)return Math.ceil(s)
throw A.c(A.bs("Result of truncating division is "+A.b(s)+": "+A.b(a)+" ~/ "+b))},
a6(a,b){var s
if(a>0)s=this.bL(a,b)
else{s=b>31?31:b
s=a>>s>>>0}return s},
bL(a,b){return b>31?0:a>>>b},
gp(a){return A.ad(t.n)},
$ip:1}
J.b9.prototype={
gp(a){return A.ad(t.S)},
$in:1,
$ia:1}
J.c_.prototype={
gp(a){return A.ad(t.i)},
$in:1}
J.aF.prototype={
c_(a,b){var s=b.length,r=a.length
if(s>r)return!1
return b===this.aL(a,r-s)},
bh(a,b){var s=b.length
if(s>a.length)return!1
return b===a.substring(0,s)},
Z(a,b,c){return a.substring(b,A.f8(b,c,a.length))},
aL(a,b){return this.Z(a,b,null)},
aH(a,b){var s,r
if(0>=b)return""
if(b===1||a.length===0)return a
if(b!==b>>>0)throw A.c(B.L)
for(s=a,r="";;){if((b&1)===1)r=s+r
b=b>>>1
if(b===0)break
s+=s}return r},
c4(a,b){var s=a.length,r=b.length
if(s+r>s)s-=r
return a.lastIndexOf(b,s)},
j(a){return a},
gq(a){var s,r,q
for(s=a.length,r=0,q=0;q<s;++q){r=r+a.charCodeAt(q)&536870911
r=r+((r&524287)<<10)&536870911
r^=r>>6}r=r+((r&67108863)<<3)&536870911
r^=r>>11
return r+((r&16383)<<15)&536870911},
gp(a){return A.ad(t.N)},
gl(a){return a.length},
i(a,b){if(!(b.cm(0,0)&&b.cn(0,a.length)))throw A.c(A.eI(a,b))
return a[b]},
$in:1,
$ia9:1}
A.bx.prototype={
b_(a,b){var s,r,q,p,o,n,m=this,l=b.length
if(l===0)return
s=m.a+l
r=m.b
q=r.length
if(q<s){p=s*2
if(p<1024)p=1024
else{o=p-1
o|=B.f.a6(o,1)
o|=o>>>2
o|=o>>>4
o|=o>>>8
p=((o|o>>>16)>>>0)+1}n=new Uint8Array(p)
B.d.aJ(n,0,q,r)
m.b=n
r=n}B.d.aJ(r,m.a,s,b)
m.a=s},
aE(){var s=this
if(s.a===0)return $.cz()
return new Uint8Array(A.ac(J.eS(B.d.gG(s.b),s.b.byteOffset,s.a)))},
gl(a){return this.a}}
A.bd.prototype={
j(a){return"LateInitializationError: "+this.a}}
A.d6.prototype={}
A.i.prototype={}
A.a8.prototype={
gu(a){var s=this
return new A.aG(s,s.gl(s),A.av(s).k("aG<a8.E>"))},
W(a,b,c){return new A.a0(this,b,A.av(this).k("@<a8.E>").A(c).k("a0<1,2>"))}}
A.aG.prototype={
gm(){var s=this.d
return s==null?this.$ti.c.a(s):s},
n(){var s,r=this,q=r.a,p=J.dV(q),o=p.gl(q)
if(r.b!==o)throw A.c(A.aC(q))
s=r.c
if(s>=o){r.d=null
return!1}r.d=p.U(q,s);++r.c
return!0}}
A.a_.prototype={
gu(a){var s=this.a
return new A.c4(s.gu(s),this.b,A.av(this).k("c4<1,2>"))},
gl(a){var s=this.a
return s.gl(s)}}
A.b5.prototype={$ii:1}
A.c4.prototype={
n(){var s=this,r=s.b
if(r.n()){s.a=s.c.$1(r.gm())
return!0}s.a=null
return!1},
gm(){var s=this.a
return s==null?this.$ti.y[1].a(s):s}}
A.a0.prototype={
gl(a){return J.b2(this.a)},
U(a,b){return this.b.$1(J.h9(this.a,b))}}
A.aq.prototype={
gu(a){return new A.cl(J.cB(this.a),this.b)},
W(a,b,c){return new A.a_(this,b,this.$ti.k("@<1>").A(c).k("a_<1,2>"))}}
A.cl.prototype={
n(){var s,r
for(s=this.a,r=this.b;s.n();)if(r.$1(s.gm()))return!0
return!1},
gm(){return this.a.gm()}}
A.b8.prototype={}
A.bp.prototype={}
A.dd.prototype={
B(a){var s,r,q=this,p=new RegExp(q.a).exec(a)
if(p==null)return null
s=Object.create(null)
r=q.b
if(r!==-1)s.arguments=p[r+1]
r=q.c
if(r!==-1)s.argumentsExpr=p[r+1]
r=q.d
if(r!==-1)s.expr=p[r+1]
r=q.e
if(r!==-1)s.method=p[r+1]
r=q.f
if(r!==-1)s.receiver=p[r+1]
return s}}
A.bn.prototype={
j(a){return"Null check operator used on a null value"}}
A.c0.prototype={
j(a){var s,r=this,q="NoSuchMethodError: method not found: '",p=r.b
if(p==null)return"NoSuchMethodError: "+r.a
s=r.c
if(s==null)return q+p+"' ("+r.a+")"
return q+p+"' on '"+s+"' ("+r.a+")"}}
A.ck.prototype={
j(a){var s=this.a
return s.length===0?"Error":"Error: "+s}}
A.d5.prototype={
j(a){return"Throw of null ('"+(this.a===null?"null":"undefined")+"' from JavaScript)"}}
A.b7.prototype={}
A.bF.prototype={
j(a){var s,r=this.b
if(r!=null)return r
r=this.a
s=r!==null&&typeof r==="object"?r.stack:null
return this.b=s==null?"":s},
$iM:1}
A.ai.prototype={
j(a){var s=this.constructor,r=s==null?null:s.name
return"Closure '"+A.fT(r==null?"unknown":r)+"'"},
gcl(){return this},
$C:"$1",
$R:1,
$D:null}
A.cF.prototype={$C:"$0",$R:0}
A.cG.prototype={$C:"$2",$R:2}
A.dc.prototype={}
A.d9.prototype={
j(a){var s=this.$static_name
if(s==null)return"Closure of unknown static method"
return"Closure '"+A.fT(s)+"'"}}
A.b3.prototype={
E(a,b){if(b==null)return!1
if(this===b)return!0
if(!(b instanceof A.b3))return!1
return this.$_target===b.$_target&&this.a===b.a},
gq(a){return(A.eg(this.a)^A.bo(this.$_target))>>>0},
j(a){return"Closure '"+this.$_name+"' of "+("Instance of '"+A.cf(this.a)+"'")}}
A.cg.prototype={
j(a){return"RuntimeError: "+this.a}}
A.an.prototype={
gl(a){return this.a},
gab(){return new A.be(this,this.$ti.k("be<1>"))},
a8(a){var s=this.b
if(s==null)return!1
return s[a]!=null},
i(a,b){var s,r,q,p,o=null
if(typeof b=="string"){s=this.b
if(s==null)return o
r=s[b]
q=r==null?o:r.b
return q}else if(typeof b=="number"&&(b&0x3fffffff)===b){p=this.c
if(p==null)return o
r=p[b]
q=r==null?o:r.b
return q}else return this.c3(b)},
c3(a){var s,r,q=this.d
if(q==null)return null
s=this.bx(q,a)
r=this.b6(s,a)
if(r<0)return null
return s[r].b},
t(a,b,c){var s,r,q,p,o,n,m=this
if(typeof b=="string"){s=m.b
m.aM(s==null?m.b=m.an():s,b,c)}else if(typeof b=="number"&&(b&0x3fffffff)===b){r=m.c
m.aM(r==null?m.c=m.an():r,b,c)}else{q=m.d
if(q==null)q=m.d=m.an()
p=J.cA(b)&1073741823
o=q[p]
if(o==null)q[p]=[m.ao(b,c)]
else{n=m.b6(o,b)
if(n>=0)o[n].b=c
else o.push(m.ao(b,c))}}},
c8(a,b){var s,r,q=this
if(q.a8(a)){s=q.i(0,a)
return s==null?q.$ti.y[1].a(s):s}r=b.$0()
q.t(0,a,r)
return r},
cc(a,b){var s=this.bE(this.b,b)
return s},
aB(a,b){var s=this,r=s.e,q=s.r
while(r!=null){b.$2(r.a,r.b)
if(q!==s.r)throw A.c(A.aC(s))
r=r.c}},
aM(a,b,c){var s=a[b]
if(s==null)a[b]=this.ao(b,c)
else s.b=c},
bE(a,b){var s
if(a==null)return null
s=a[b]
if(s==null)return null
this.bP(s)
delete a[b]
return s.b},
aW(){this.r=this.r+1&1073741823},
ao(a,b){var s,r=this,q=new A.d0(a,b)
if(r.e==null)r.e=r.f=q
else{s=r.f
s.toString
q.d=s
r.f=s.c=q}++r.a
r.aW()
return q},
bP(a){var s=this,r=a.d,q=a.c
if(r==null)s.e=q
else r.c=q
if(q==null)s.f=r
else q.d=r;--s.a
s.aW()},
bx(a,b){return a[J.cA(b)&1073741823]},
b6(a,b){var s,r
if(a==null)return-1
s=a.length
for(r=0;r<s;++r)if(J.eP(a[r].a,b))return r
return-1},
j(a){return A.f2(this)},
an(){var s=Object.create(null)
s["<non-identifier-key>"]=s
delete s["<non-identifier-key>"]
return s}}
A.d0.prototype={}
A.be.prototype={
gl(a){return this.a.a},
gu(a){var s=this.a
return new A.c3(s,s.r,s.e)}}
A.c3.prototype={
gm(){return this.d},
n(){var s,r=this,q=r.a
if(r.b!==q.r)throw A.c(A.aC(q))
s=r.c
if(s==null){r.d=null
return!1}else{r.d=s.a
r.c=s.c
return!0}}}
A.e0.prototype={
$1(a){return this.a(a)},
$S:13}
A.e1.prototype={
$2(a,b){return this.a(a,b)},
$S:14}
A.e2.prototype={
$1(a){return this.a(a)},
$S:15}
A.aK.prototype={
gp(a){return B.R},
a7(a,b,c){return c==null?new Uint8Array(a,b):new Uint8Array(a,b,c)},
b1(a){return this.a7(a,0,null)},
$in:1,
$ib4:1}
A.aJ.prototype={$iaJ:1}
A.bk.prototype={
gG(a){if(((a.$flags|0)&2)!==0)return new A.cx(a.buffer)
else return a.buffer},
by(a,b,c,d){var s=A.a1(b,0,c,d,null)
throw A.c(s)},
aR(a,b,c,d){if(b>>>0!==b||b>c)this.by(a,b,c,d)}}
A.cx.prototype={
a7(a,b,c){var s=A.G(this.a,b,c)
s.$flags=3
return s},
b1(a){return this.a7(0,0,null)},
$ib4:1}
A.bh.prototype={
gp(a){return B.S},
bK(a,b,c){return a.setInt8(b,c)},
$in:1,
$ier:1}
A.aL.prototype={
gl(a){return a.length},
$iK:1}
A.bi.prototype={
i(a,b){A.au(b,a,a.length)
return a[b]},
$ii:1,
$id:1,
$iq:1}
A.bj.prototype={
aJ(a,b,c,d){var s,r,q,p
a.$flags&2&&A.Y(a,5)
s=a.length
this.aR(a,b,s,"start")
this.aR(a,c,s,"end")
if(b>c)A.O(A.a1(b,0,c,null,null))
r=c-b
q=d.length
if(q<r)A.O(A.d8("Not enough elements"))
p=q!==r?d.subarray(0,r):d
a.set(p,b)
return},
$ii:1,
$id:1,
$iq:1}
A.c5.prototype={
gp(a){return B.T},
$in:1,
$icK:1}
A.c6.prototype={
gp(a){return B.U},
$in:1,
$icL:1}
A.c7.prototype={
gp(a){return B.V},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$icV:1}
A.c8.prototype={
gp(a){return B.W},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$icW:1}
A.c9.prototype={
gp(a){return B.X},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$icX:1}
A.ca.prototype={
gp(a){return B.a_},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$idf:1}
A.cb.prototype={
gp(a){return B.a0},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$idg:1}
A.bl.prototype={
gp(a){return B.a1},
gl(a){return a.length},
i(a,b){A.au(b,a,a.length)
return a[b]},
$in:1,
$idh:1}
A.bm.prototype={
gp(a){return B.a2},
gl(a){return a.length},
i(a,b){A.au(b,a,a.length)
return a[b]},
v(a,b,c){return new Uint8Array(a.subarray(b,A.io(b,c,a.length)))},
aK(a,b){return this.v(a,b,null)},
$in:1,
$ici:1}
A.bB.prototype={}
A.bC.prototype={}
A.bD.prototype={}
A.bE.prototype={}
A.U.prototype={
k(a){return A.dL(v.typeUniverse,this,a)},
A(a){return A.i9(v.typeUniverse,this,a)}}
A.cs.prototype={}
A.dJ.prototype={
j(a){return A.N(this.a,null)}}
A.cr.prototype={
j(a){return this.a}}
A.bI.prototype={$ia2:1}
A.dl.prototype={
$1(a){var s=this.a,r=s.a
s.a=null
r.$0()},
$S:6}
A.dk.prototype={
$1(a){var s,r
this.a.a=a
s=this.b
r=this.c
s.firstChild?s.removeChild(r):s.appendChild(r)},
$S:16}
A.dm.prototype={
$0(){this.a.$0()},
$S:7}
A.dn.prototype={
$0(){this.a.$0()},
$S:7}
A.dH.prototype={
bl(a,b){if(self.setTimeout!=null)self.setTimeout(A.bP(new A.dI(this,b),0),a)
else throw A.c(A.bs("`setTimeout()` not found."))}}
A.dI.prototype={
$0(){this.b.$0()},
$S:0}
A.cm.prototype={
aw(a){var s,r=this
if(a==null)a=r.$ti.c.a(a)
if(!r.b)r.a.ag(a)
else{s=r.a
if(r.$ti.k("R<1>").b(a))s.aQ(a)
else s.aT(a)}},
az(a,b){var s
if(b==null)b=A.cC(a)
s=this.a
if(this.b)s.a0(new A.Q(a,b))
else s.ah(new A.Q(a,b))}}
A.dN.prototype={
$1(a){return this.a.$2(0,a)},
$S:3}
A.dO.prototype={
$2(a,b){this.a.$2(1,new A.b7(a,b))},
$S:17}
A.dR.prototype={
$2(a,b){this.a(a,b)},
$S:18}
A.Q.prototype={
j(a){return A.b(this.a)},
$it:1,
gN(){return this.b}}
A.aP.prototype={}
A.bu.prototype={
ap(){},
aq(){}}
A.aQ.prototype={
gam(){return this.c<4},
bM(a,b,c,d){var s,r,q,p,o,n,m=this
if((m.c&4)!==0){s=$.o
r=new A.by(s)
A.fR(r.gbz())
if(c!=null)r.c=s.a1(s,c)
return r}s=$.o
r=d?1:0
q=b!=null?32:0
p=s.a2(s,a)
A.hT(s,b)
s.a1(s,c==null?A.j3():c)
o=new A.bu(m,p,s,r|q)
o.CW=o
o.ch=o
o.ay=m.c&1
n=m.e
m.e=o
o.ch=null
o.CW=n
if(n==null)m.d=o
else n.ch=o
if(m.d===o)A.fE(m.a)
return o},
ae(){if((this.c&4)!==0)return new A.ap("Cannot add new events after calling close")
return new A.ap("Cannot add new events while doing an addStream")},
bv(a){var s,r,q,p,o=this,n=o.c
if((n&2)!==0)throw A.c(A.d8(u.o))
s=o.d
if(s==null)return
r=n&1
o.c=n^3
while(s!=null){n=s.ay
if((n&1)===r){s.ay=n|2
a.$1(s)
n=s.ay^=1
q=s.ch
if((n&4)!==0){p=s.CW
if(p==null)o.d=q
else p.ch=q
if(q==null)o.e=p
else q.CW=p
s.CW=s
s.ch=s}s.ay=n&4294967293
s=q}else s=s.ch}o.c&=4294967293
if(o.d==null)o.aP()},
aP(){if((this.c&4)!==0)if(null.gco())null.ag(null)
A.fE(this.b)}}
A.bH.prototype={
gam(){return A.aQ.prototype.gam.call(this)&&(this.c&2)===0},
ae(){if((this.c&2)!==0)return new A.ap(u.o)
return this.bj()},
a5(a){var s=this,r=s.d
if(r==null)return
if(r===s.e){s.c|=2
r.aN(a)
s.c&=4294967293
if(s.d==null)s.aP()
return}s.bv(new A.dG(s,a))}}
A.dG.prototype={
$1(a){a.aN(this.b)},
$S(){return this.a.$ti.k("~(ar<1>)")}}
A.co.prototype={
az(a,b){var s=this.a
if((s.a&30)!==0)throw A.c(A.d8("Future already completed"))
s.ah(A.iz(a,b))},
b2(a){return this.az(a,null)}}
A.bt.prototype={
aw(a){var s=this.a
if((s.a&30)!==0)throw A.c(A.d8("Future already completed"))
s.ag(a)}}
A.aR.prototype={
c7(a){var s
if((this.c&15)!==6)return!0
s=this.b.b
return s.a4(s,this.d,a.a)},
c2(a){var s,r=this.e,q=null,p=a.a,o=this.b.b
if(t.Q.b(r))q=o.bG(o,r,p,a.b)
else q=o.a4(o,r,p)
try{p=q
return p}catch(s){if(t._.b(A.H(s))){if((this.c&1)!==0)throw A.c(A.Z("The error handler of Future.then must return a value of the returned future's type","onError"))
throw A.c(A.Z("The error handler of Future.catchError must return a value of the future's type","onError"))}else throw s}}}
A.x.prototype={
ac(a,b,c){var s,r,q=$.o
if(q===B.k){if(b!=null&&!t.Q.b(b)&&!t.v.b(b))throw A.c(A.eq(b,"onError",u.c))}else{a=q.a2(q,a)
if(b!=null)b=A.iQ(b,q)}s=new A.x(q,c.k("x<0>"))
r=b==null?1:3
this.af(new A.aR(s,r,a,b,this.$ti.k("@<1>").A(c).k("aR<1,2>")))
return s},
cg(a,b){return this.ac(a,null,b)},
aZ(a,b,c){var s=new A.x($.o,c.k("x<0>"))
this.af(new A.aR(s,19,a,b,this.$ti.k("@<1>").A(c).k("aR<1,2>")))
return s},
bJ(a){this.a=this.a&1|16
this.c=a},
a_(a){this.a=a.a&30|this.a&1
this.c=a.c},
af(a){var s=this,r=s.a
if(r<=3){a.a=s.c
s.c=a}else{if((r&4)!==0){r=s.c
if((r.a&24)===0){r.af(a)
return}s.a_(r)}r=s.b
r.R(r,new A.dt(s,a))}},
aX(a){var s,r,q,p,o,n=this,m={}
m.a=a
if(a==null)return
s=n.a
if(s<=3){r=n.c
n.c=a
if(r!=null){q=a.a
for(p=a;q!=null;p=q,q=o)o=q.a
p.a=r}}else{if((s&4)!==0){s=n.c
if((s.a&24)===0){s.aX(a)
return}n.a_(s)}m.a=n.a3(a)
s=n.b
s.R(s,new A.dx(m,n))}},
P(){var s=this.c
this.c=null
return this.a3(s)},
a3(a){var s,r,q
for(s=a,r=null;s!=null;r=s,s=q){q=s.a
s.a=r}return r},
aT(a){var s=this,r=s.P()
s.a=8
s.c=a
A.as(s,r)},
bs(a){var s=this.P()
this.a_(a)
A.as(this,s)},
a0(a){var s=this.P()
this.bJ(a)
A.as(this,s)},
br(a,b){this.a0(new A.Q(a,b))},
ag(a){if(this.$ti.k("R<1>").b(a)){this.aQ(a)
return}this.bo(a)},
bo(a){var s
this.a^=2
s=this.b
s.R(s,new A.dv(this,a))},
aQ(a){A.ev(a,this,!1)
return},
ah(a){var s
this.a^=2
s=this.b
s.R(s,new A.du(this,a))},
$iR:1}
A.dt.prototype={
$0(){A.as(this.a,this.b)},
$S:0}
A.dx.prototype={
$0(){A.as(this.b,this.a.a)},
$S:0}
A.dw.prototype={
$0(){A.ev(this.a.a,this.b,!0)},
$S:0}
A.dv.prototype={
$0(){this.a.aT(this.b)},
$S:0}
A.du.prototype={
$0(){this.a.a0(this.b)},
$S:0}
A.dA.prototype={
$0(){var s,r,q,p,o,n,m,l,k=this,j=null
try{q=k.a.a
p=q.b.b
j=p.av(p,q.d)}catch(o){s=A.H(o)
r=A.ae(o)
if(k.c&&k.b.a.c.a===s){q=k.a
q.c=k.b.a.c}else{q=s
p=r
if(p==null)p=A.cC(q)
n=k.a
n.c=new A.Q(q,p)
q=n}q.b=!0
return}if(j instanceof A.x&&(j.a&24)!==0){if((j.a&16)!==0){q=k.a
q.c=j.c
q.b=!0}return}if(j instanceof A.x){m=k.b.a
l=new A.x(m.b,m.$ti)
j.ac(new A.dB(l,m),new A.dC(l),t.H)
q=k.a
q.c=l
q.b=!1}},
$S:0}
A.dB.prototype={
$1(a){this.a.bs(this.b)},
$S:6}
A.dC.prototype={
$2(a,b){this.a.a0(new A.Q(a,b))},
$S:19}
A.dz.prototype={
$0(){var s,r,q,p,o,n
try{q=this.a
p=q.a
o=p.b.b
q.c=o.a4(o,p.d,this.b)}catch(n){s=A.H(n)
r=A.ae(n)
q=s
p=r
if(p==null)p=A.cC(q)
o=this.a
o.c=new A.Q(q,p)
o.b=!0}},
$S:0}
A.dy.prototype={
$0(){var s,r,q,p,o,n,m,l=this
try{s=l.a.a.c
p=l.b
if(p.a.c7(s)&&p.a.e!=null){p.c=p.a.c2(s)
p.b=!1}}catch(o){r=A.H(o)
q=A.ae(o)
p=l.a.a.c
if(p.a===r){n=l.b
n.c=p
p=n}else{p=r
n=q
if(n==null)n=A.cC(p)
m=l.b
m.c=new A.Q(p,n)
p=m}p.b=!0}},
$S:0}
A.cn.prototype={}
A.aN.prototype={
gl(a){var s={},r=new A.x($.o,t.aQ)
s.a=0
this.b7(new A.da(s,this),!0,new A.db(s,r),r.gbq())
return r}}
A.da.prototype={
$1(a){++this.a.a},
$S(){return this.b.$ti.k("~(1)")}}
A.db.prototype={
$0(){var s=this.b,r=this.a.a,q=s.P()
s.a=8
s.c=r
A.as(s,q)},
$S:0}
A.bv.prototype={
gq(a){return(A.bo(this.a)^892482866)>>>0},
E(a,b){if(b==null)return!1
if(this===b)return!0
return b instanceof A.aP&&b.a===this.a}}
A.bw.prototype={
ap(){},
aq(){}}
A.ar.prototype={
aN(a){var s=this.e
if((s&8)!==0)return
if(s<64)this.a5(a)
else this.bn(new A.cp(a))},
ap(){},
aq(){},
bn(a){var s,r,q=this,p=q.r
if(p==null)p=q.r=new A.cu()
s=p.c
if(s==null)p.b=p.c=a
else p.c=s.a=a
r=q.e
if((r&128)===0){r|=128
q.e=r
if(r<256)p.aI(q)}},
a5(a){var s=this,r=s.e
s.e=r|64
s.d.cf(s.a,a)
s.e&=4294967231
s.bp((r&4)!==0)},
bp(a){var s,r,q=this,p=q.e
if((p&128)!==0&&q.r.c==null){p=q.e=p&4294967167
s=!1
if((p&4)!==0)if(p<256){s=q.r
s=s==null?null:s.c==null
s=s!==!1}if(s){p&=4294967291
q.e=p}}for(;;a=r){if((p&8)!==0){q.r=null
return}r=(p&4)!==0
if(a===r)break
q.e=p^64
if(r)q.ap()
else q.aq()
p=q.e&=4294967231}if((p&128)!==0&&p<256)q.r.aI(q)}}
A.bG.prototype={
b7(a,b,c,d){return this.a.bM(a,d,c,b===!0)},
c6(a){return this.b7(a,null,null,null)}}
A.cq.prototype={}
A.cp.prototype={}
A.cu.prototype={
aI(a){var s=this,r=s.a
if(r===1)return
if(r>=1){s.a=1
return}A.fR(new A.dF(s,a))
s.a=1}}
A.dF.prototype={
$0(){var s,r,q=this.a,p=q.a
q.a=0
if(p===3)return
s=q.b
r=s.a
q.b=r
if(r==null)q.c=null
this.b.a5(s.b)},
$S:0}
A.by.prototype={
bA(){var s,r=this,q=r.a-1
if(q===0){r.a=-1
s=r.c
if(s!=null){r.c=null
r.b.cd(s)}}else r.a=q}}
A.cv.prototype={}
A.di.prototype={
cd(a){var s,r,q,p,o=this
try{q=o.av(o,a)
return q}catch(p){s=A.H(p)
r=A.ae(p)
o.O(o,s,r)}},
ce(a,b){var s,r,q,p,o=this
try{q=o.a4(o,a,b)
return q}catch(p){s=A.H(p)
r=A.ae(p)
o.O(o,s,r)}},
cf(a,b){return this.ce(a,b,t.z)},
bQ(a,b){return new A.dj(this,this.a1(this,a),b)},
i(a,b){var s
while(!1){s=null.gcs(null)[b]
return s}return null},
O(a,b,c){var s,r,q,p,o,n,m,l=null
if(l==null){A.iR(b,c)
return}s=l.gaF()
r=s.gcp()
q=$.o
try{$.o=r
l.c1(s,s.gar(),a,b,c)
$.o=q}catch(n){p=A.H(n)
o=A.ae(n)
$.o=q
m=b===p?c:o
r.O(s,p,m)}},
bI(a,b){var s,r,q=$.o
if(q===a)return b.$0()
s=q
$.o=a
try{q=b.$0()
return q}finally{$.o=s}r=null.gaF()
return null.cq(r,r.gar(),a,b)},
av(a,b){return this.bI(a,b,t.z)},
bH(a,b,c){var s,r,q=$.o
if(q===a)return b.$1(c)
s=q
$.o=a
try{q=b.$1(c)
return q}finally{$.o=s}r=null.gaF()
return null.c1(r,r.gar(),a,b,c)},
a4(a,b,c){var s=t.z
return this.bH(a,b,c,s,s)},
bF(a,b,c,d){var s,r,q=$.o
if(q===a)return b.$2(c,d)
s=q
$.o=a
try{q=b.$2(c,d)
return q}finally{$.o=s}r=null.gaF()
return null.cr(r,r.gar(),a,b,c,d)},
bG(a,b,c,d){var s=t.z
return this.bF(a,b,c,d,s,s,s)},
bC(a,b){return b},
a1(a,b){return this.bC(a,b,t.z)},
bD(a,b){return b},
a2(a,b){var s=t.z
return this.bD(a,b,s,s)},
bB(a,b){return b},
au(a,b){var s=t.z
return this.bB(a,b,s,s,s)},
bu(a,b,c){return null},
R(a,b){A.eE(a,b)
return}}
A.dj.prototype={
$0(){var s=this.a
return s.av(s,this.b)},
$S(){return this.c.k("0()")}}
A.dQ.prototype={
$0(){A.hl(this.a,this.b)},
$S:0}
A.bz.prototype={
gl(a){return this.a},
gab(){return new A.bA(this,this.$ti.k("bA<1>"))},
a8(a){var s,r
if(typeof a=="string"&&a!=="__proto__"){s=this.b
return s==null?!1:s[a]!=null}else if(typeof a=="number"&&(a&1073741823)===a){r=this.c
return r==null?!1:r[a]!=null}else return this.bt(a)},
bt(a){var s=this.d
if(s==null)return!1
return this.al(this.aS(s,a),a)>=0},
i(a,b){var s,r,q
if(typeof b=="string"&&b!=="__proto__"){s=this.b
r=s==null?null:A.fh(s,b)
return r}else if(typeof b=="number"&&(b&1073741823)===b){q=this.c
r=q==null?null:A.fh(q,b)
return r}else return this.bw(b)},
bw(a){var s,r,q=this.d
if(q==null)return null
s=this.aS(q,a)
r=this.al(s,a)
return r<0?null:s[r+1]},
t(a,b,c){var s,r,q,p,o,n,m=this
if(typeof b=="string"&&b!=="__proto__"){s=m.b
m.aO(s==null?m.b=A.ew():s,b,c)}else if(typeof b=="number"&&(b&1073741823)===b){r=m.c
m.aO(r==null?m.c=A.ew():r,b,c)}else{q=m.d
if(q==null)q=m.d=A.ew()
p=A.eg(b)&1073741823
o=q[p]
if(o==null){A.ex(q,p,[b,c]);++m.a
m.e=null}else{n=m.al(o,b)
if(n>=0)o[n+1]=c
else{o.push(b,c);++m.a
m.e=null}}}},
aB(a,b){var s,r,q,p,o,n=this,m=n.aU()
for(s=m.length,r=n.$ti.y[1],q=0;q<s;++q){p=m[q]
o=n.i(0,p)
b.$2(p,o==null?r.a(o):o)
if(m!==n.e)throw A.c(A.aC(n))}},
aU(){var s,r,q,p,o,n,m,l,k,j,i=this,h=i.e
if(h!=null)return h
h=A.f0(i.a,null,!1,t.z)
s=i.b
r=0
if(s!=null){q=Object.getOwnPropertyNames(s)
p=q.length
for(o=0;o<p;++o){h[r]=q[o];++r}}n=i.c
if(n!=null){q=Object.getOwnPropertyNames(n)
p=q.length
for(o=0;o<p;++o){h[r]=+q[o];++r}}m=i.d
if(m!=null){q=Object.getOwnPropertyNames(m)
p=q.length
for(o=0;o<p;++o){l=m[q[o]]
k=l.length
for(j=0;j<k;j+=2){h[r]=l[j];++r}}}return i.e=h},
aO(a,b,c){if(a[b]==null){++this.a
this.e=null}A.ex(a,b,c)},
aS(a,b){return a[A.eg(b)&1073741823]}}
A.aS.prototype={
al(a,b){var s,r,q
if(a==null)return-1
s=a.length
for(r=0;r<s;r+=2){q=a[r]
if(q==null?b==null:q===b)return r}return-1}}
A.bA.prototype={
gl(a){return this.a.a},
gu(a){var s=this.a
return new A.ct(s,s.aU(),this.$ti.k("ct<1>"))}}
A.ct.prototype={
gm(){var s=this.d
return s==null?this.$ti.c.a(s):s},
n(){var s=this,r=s.b,q=s.c,p=s.a
if(r!==p.e)throw A.c(A.aC(p))
else if(q>=r.length){s.d=null
return!1}else{s.d=r[q]
s.c=q+1
return!0}}}
A.u.prototype={
gu(a){return new A.aG(a,a.length,A.aZ(a).k("aG<u.E>"))},
U(a,b){return a[b]},
W(a,b,c){return new A.a0(a,b,A.aZ(a).k("@<u.E>").A(c).k("a0<1,2>"))},
j(a){return A.cY(a,"[","]")}}
A.ao.prototype={
aB(a,b){var s,r,q,p
for(s=this.gab(),s=s.gu(s),r=A.av(this).y[1];s.n();){q=s.gm()
p=this.i(0,q)
b.$2(q,p==null?r.a(p):p)}},
gl(a){var s=this.gab()
return s.gl(s)},
j(a){return A.f2(this)},
$ibg:1}
A.d3.prototype={
$2(a,b){var s,r=this.a
if(!r.a)this.b.a+=", "
r.a=!1
r=this.b
s=A.b(a)
r.a=(r.a+=s)+": "
s=A.b(b)
r.a+=s},
$S:20}
A.cE.prototype={
H(a){var s=a.length
if(s===0)return""
s=new A.dq("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/").bW(a,0,s,!0)
s.toString
return A.hI(s)}}
A.dq.prototype={
bW(a,b,c,d){var s,r=this.a,q=(r&3)+(c-b),p=B.f.bN(q,3),o=p*4
if(q-p*3>0)o+=4
s=new Uint8Array(o)
this.a=A.hS(this.b,a,b,c,!0,s,0,r)
if(o>0)return s
return null}}
A.cD.prototype={
H(a){var s,r,q,p=A.f8(0,null,a.length)
if(0===p)return new Uint8Array(0)
s=new A.dp()
r=s.bR(a,0,p)
r.toString
q=s.a
if(q<-1)A.O(A.aE("Missing padding character",a,p))
if(q>0)A.O(A.aE("Invalid length, must be multiple of four",a,p))
s.a=-1
return r}}
A.dp.prototype={
bR(a,b,c){var s,r=this,q=r.a
if(q<0){r.a=A.ff(a,b,c,q)
return null}if(b===c)return new Uint8Array(0)
s=A.hP(a,b,c,q)
r.a=A.hR(a,b,c,s,0,r.a)
return s}}
A.bU.prototype={}
A.bV.prototype={
E(a,b){if(b==null)return!1
return b instanceof A.bV&&this.a===b.a&&this.b===b.b&&this.c===b.c},
gq(a){return A.hv(this.a,this.b)},
j(a){var s=this,r=A.hj(A.hD(s)),q=A.bW(A.hB(s)),p=A.bW(A.hx(s)),o=A.bW(A.hy(s)),n=A.bW(A.hA(s)),m=A.bW(A.hC(s)),l=A.eY(A.hz(s)),k=s.b,j=k===0?"":A.eY(k)
k=r+"-"+q
if(s.c)return k+"-"+p+" "+o+":"+n+":"+m+"."+l+j+"Z"
else return k+"-"+p+" "+o+":"+n+":"+m+"."+l+j}}
A.dr.prototype={
j(a){return this.ai()}}
A.t.prototype={
gN(){return A.hw(this)}}
A.bR.prototype={
j(a){var s=this.a
if(s!=null)return"Assertion failed: "+A.cJ(s)
return"Assertion failed"}}
A.a2.prototype={}
A.V.prototype={
gak(){return"Invalid argument"+(!this.a?"(s)":"")},
gaj(){return""},
j(a){var s=this,r=s.c,q=r==null?"":" ("+r+")",p=s.d,o=p==null?"":": "+A.b(p),n=s.gak()+q+o
if(!s.a)return n
return n+s.gaj()+": "+A.cJ(s.gaC())},
gaC(){return this.b}}
A.aM.prototype={
gaC(){return this.b},
gak(){return"RangeError"},
gaj(){var s,r=this.e,q=this.f
if(r==null)s=q!=null?": Not less than or equal to "+A.b(q):""
else if(q==null)s=": Not greater than or equal to "+A.b(r)
else if(q>r)s=": Not in inclusive range "+A.b(r)+".."+A.b(q)
else s=q<r?": Valid value range is empty":": Only valid value is "+A.b(r)
return s}}
A.bX.prototype={
gaC(){return this.b},
gak(){return"RangeError"},
gaj(){if(this.b<0)return": index must not be negative"
var s=this.f
if(s===0)return": no indices are valid"
return": index should be less than "+s},
gl(a){return this.f}}
A.br.prototype={
j(a){return"Unsupported operation: "+this.a}}
A.cj.prototype={
j(a){return"UnimplementedError: "+this.a}}
A.ap.prototype={
j(a){return"Bad state: "+this.a}}
A.bT.prototype={
j(a){var s=this.a
if(s==null)return"Concurrent modification during iteration."
return"Concurrent modification during iteration: "+A.cJ(s)+"."}}
A.cc.prototype={
j(a){return"Out of Memory"},
gN(){return null},
$it:1}
A.bq.prototype={
j(a){return"Stack Overflow"},
gN(){return null},
$it:1}
A.ds.prototype={
j(a){return"Exception: "+this.a}}
A.cM.prototype={
j(a){var s,r,q,p,o,n,m,l,k,j,i=this.a,h=""!==i?"FormatException: "+i:"FormatException",g=this.c,f=this.b,e=g<0||g>f.length
if(e)g=null
if(g==null){if(f.length>78)f=B.i.Z(f,0,75)+"..."
return h+"\n"+f}for(s=1,r=0,q=!1,p=0;p<g;++p){o=f.charCodeAt(p)
if(o===10){if(r!==p||!q)++s
r=p+1
q=!1}else if(o===13){++s
r=p+1
q=!0}}h=s>1?h+(" (at line "+s+", character "+(g-r+1)+")\n"):h+(" (at character "+(g+1)+")\n")
n=f.length
for(p=g;p<n;++p){o=f.charCodeAt(p)
if(o===10||o===13){n=p
break}}m=""
if(n-r>78){l="..."
if(g-r<75){k=r+75
j=r}else{if(n-g<75){j=n-75
k=n
l=""}else{j=g-36
k=g+36}m="..."}}else{k=n
j=r
l=""}return h+m+B.i.Z(f,j,k)+l+"\n"+B.i.aH(" ",g-j+m.length)+"^\n"}}
A.d.prototype={
W(a,b,c){return A.ht(this,b,A.av(this).k("d.E"),c)},
gl(a){var s,r=this.gu(this)
for(s=0;r.n();)++s
return s},
U(a,b){var s,r
A.f7(b,"index")
s=this.gu(this)
for(r=b;s.n();){if(r===0)return s.gm();--r}throw A.c(A.eZ(b,b-r,this,"index"))},
j(a){return A.hn(this,"(",")")}}
A.w.prototype={
gq(a){return A.f.prototype.gq.call(this,0)},
j(a){return"null"}}
A.f.prototype={$if:1,
E(a,b){return this===b},
gq(a){return A.bo(this)},
j(a){return"Instance of '"+A.cf(this)+"'"},
gp(a){return A.jc(this)},
toString(){return this.j(this)}}
A.cw.prototype={
j(a){return""},
$iM:1}
A.ch.prototype={
gl(a){return this.a.length},
j(a){var s=this.a
return s.charCodeAt(0)==0?s:s}}
A.d4.prototype={
j(a){return"Promise was rejected with a value of `"+(this.a?"undefined":"null")+"`."}}
A.cU.prototype={
$2(a,b){this.a.ac(new A.cS(a),new A.cT(b),t.X)},
$S:21}
A.cS.prototype={
$1(a){var s=this.a
s.call(s,a)
return a},
$S:4}
A.cT.prototype={
$2(a,b){var s=A.ip(a,b),r=this.a
r.call(r,s)
return s},
$S:22}
A.e4.prototype={
$1(a){var s,r,q,p
if(A.fC(a))return a
s=this.a
if(s.a8(a))return s.i(0,a)
if(t.f.b(a)){r={}
s.t(0,a,r)
for(s=a.gab(),s=s.gu(s);s.n();){q=s.gm()
r[q]=this.$1(a.i(0,q))}return r}else if(t.d.b(a)){p=[]
s.t(0,a,p)
B.A.b0(p,J.ha(a,this,t.z))
return p}else return a},
$S:4}
A.eh.prototype={
$1(a){return this.a.aw(a)},
$S:3}
A.ei.prototype={
$1(a){if(a==null)return this.a.b2(new A.d4(a===undefined))
return this.a.b2(a)},
$S:3}
A.dS.prototype={
$1(a){var s,r,q,p,o,n,m,l,k,j,i,h,g
if(A.fB(a))return a
s=this.a
a.toString
if(s.a8(a))return s.i(0,a)
if(a instanceof Date){r=a.getTime()
if(r<-864e13||r>864e13)A.O(A.a1(r,-864e13,864e13,"millisecondsSinceEpoch",null))
return new A.bV(r,0,!0)}if(a instanceof RegExp)throw A.c(A.Z("structured clone of RegExp",null))
if(a instanceof Promise)return A.a5(a,t.X)
q=Object.getPrototypeOf(a)
if(q===Object.prototype||q===null){p=t.X
o=A.bf(p,p)
s.t(0,a,o)
n=Object.keys(a)
m=[]
for(s=n.length,l=0;l<n.length;n.length===s||(0,A.b0)(n),++l)m.push(A.fJ(n[l]))
for(k=0;k<n.length;++k){j=n[k]
i=m[k]
if(j!=null)o.t(0,i,this.$1(a[j]))}return o}if(a instanceof Array){h=a
o=[]
s.t(0,a,o)
g=a.length
for(k=0;k<g;++k)o.push(this.$1(h[k]))
return o}return a},
$S:4}
A.dD.prototype={
bk(){var s=self.crypto
if(s!=null)if(s.getRandomValues!=null)return
throw A.c(A.bs("No source of cryptographically secure random numbers available."))},
aD(a){var s,r,q,p,o,n,m,l,k=null
if(a<=0||a>4294967296)throw A.c(new A.aM(k,k,!1,k,k,"max must be in range 0 < max \u2264 2^32, was "+a))
if(a>255)if(a>65535)s=a>16777215?4:3
else s=2
else s=1
r=this.a
r.$flags&2&&A.Y(r,11)
r.setUint32(0,0,!1)
q=4-s
p=A.aU(Math.pow(256,s))
for(o=a-1,n=(a&o)>>>0===0;;){crypto.getRandomValues(J.eS(B.r.gG(r),q,s))
m=r.getUint32(0,!1)
if(n)return(m&o)>>>0
l=m%a
if(m-l+a<p)return l}}}
A.b6.prototype={}
A.aD.prototype={
aa(a,b){return this.bZ(a,b)},
bZ(a1,a2){var s=0,r=A.E(t.bW),q,p=2,o=[],n=this,m,l,k,j,i,h,g,f,e,d,c,b,a,a0
var $async$aa=A.F(function(a3,a4){if(a3===1){o.push(a4)
s=p}for(;;)switch(s){case 0:c=$.r()
b=""+a2.length
c.h(B.j,"encodeFunction: buffer "+b,null,null)
h=n.d.J(0)
m=h==null?null:h.b
l=0
if(m==null){c.h(B.c,"encodeFunction: no secretKey for index "+A.b(l)+", cannot encrypt",null,null)
q=null
s=1
break}h=Date.now()
g=new DataView(new ArrayBuffer(12))
f=n.a
if(f===-1)f=n.a=$.em().aD(65535)
g.setUint32(0,$.em().aD(Math.max(0,4294967295))>>>0,!1)
g.setUint32(4,h,!1)
g.setUint32(8,h-B.f.ad(f,65535),!1)
n.a=f+1
k=J.en(B.r.gG(g))
e=new DataView(new ArrayBuffer(2))
e.setInt8(0,12)
e.setInt8(1,l)
p=4
h=n.f.crypto.subtle
f=A.e(A.h(["name","AES-GCM","iv",k],t.N,t.K))
if(f==null)f=A.ab(f)
a0=t.a
s=7
return A.l(A.a5(h.encrypt(f,m,a2),t.X),$async$aa)
case 7:j=a0.a(a4)
c.h(B.b,"encodeFunction: encrypted buffer: "+b+", cipherText: "+A.G(j,0,null).length,null,null)
b=A.G(j,0,null)
q=new A.b6(b,l,k)
s=1
break
p=2
s=6
break
case 4:p=3
a=o.pop()
i=A.H(a)
$.r().h(B.c,"encodeFunction encrypt: e "+J.P(i),null,null)
throw a
s=6
break
case 3:s=2
break
case 6:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$aa,r)},
T(a,b){return this.bU(a,b)},
bU(a4,a5){var s=0,r=A.E(t.D),q,p=2,o=[],n=this,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3
var $async$T=A.F(function(a6,a7){if(a6===1){o.push(a7)
s=p}for(;;)switch(s){case 0:a1={}
a1.a=0
e=$.r()
d=a5.a
e.h(B.j,"decodeFunction: data packet lenght "+d.length,null,null)
a1.b=a1.c=null
m=0
p=4
c={}
b=a5.c
l=b.length
k=a5.b
j=b
i=d
a=a1.b=n.d.J(m)
e.h(B.b,"decodeFunction: start decrypting data packet length "+J.b2(i)+", ivLength "+A.b(l)+", keyIndex "+A.b(k)+", iv "+A.b(j),null,null)
if(a==null||!n.d.c){q=null
s=1
break}c.a=a
h=new A.cH(a1,c,n,j,i,m)
g=new A.cI(a1,c,n,h)
p=8
s=11
return A.l(h.$0(),$async$T)
case 11:p=4
s=10
break
case 8:p=7
a2=o.pop()
f=A.H(a2)
e=$.r()
e.h(B.b,"decodeFunction: kInternalError catch "+A.b(f),null,null)
s=12
return A.l(g.$0(),$async$T)
case 12:s=10
break
case 7:s=4
break
case 10:d=a1.c
if(d==null){a1=A.X(u.r)
throw A.c(a1)}c=n.d
c.r=0
c.c=!0
e.h(B.b,u.f+J.b2(i)+", decrypted: "+A.G(d,0,null).length,null,null)
a1=a1.c
a1.toString
a1=A.G(a1,0,null)
q=a1
s=1
break
p=2
s=6
break
case 4:p=3
a3=o.pop()
n.d.b3()
throw a3
s=6
break
case 3:s=2
break
case 6:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$T,r)}}
A.cH.prototype={
$0(){var s=0,r=A.E(t.H),q=this,p,o,n,m,l,k,j
var $async$$0=A.F(function(a,b){if(a===1)return A.B(b,r)
for(;;)switch(s){case 0:m=q.c
l=m.f.crypto.subtle
k=A.e(A.h(["name","AES-GCM","iv",q.d],t.N,t.K))
if(k==null)k=A.ab(k)
p=q.b
j=t.a
s=2
return A.l(A.a5(l.decrypt(k,p.a.b,q.e),t.X),$async$$0)
case 2:o=j.a(b)
k=q.a
k.c=o
l=$.r()
l.h(B.b,u.D+A.G(o,0,null).length,null,null)
n=k.c
if(n==null)throw A.c(A.X("[decryptFrameInternal] could not decrypt"))
l.h(B.b,u.D+A.G(n,0,null).length,null,null)
s=p.a!==k.b?3:4
break
case 3:l.h(B.j,u.E,null,null)
s=5
return A.l(m.d.K(p.a,q.f),$async$$0)
case 5:case 4:return A.C(null,r)}})
return A.D($async$$0,r)},
$S:2}
A.cI.prototype={
$0(){var s=0,r=A.E(t.H),q=this,p,o,n,m,l,k,j,i,h
var $async$$0=A.F(function(a,b){if(a===1)return A.B(b,r)
for(;;)switch(s){case 0:n=q.a
m=n.a
l=q.c
k=l.d
j=k.d
i=j.c
if(m>=i||i<=0)throw A.c(A.X(u.u))
m=q.b
s=2
return A.l(k.L(m.a.a,j.b),$async$$0)
case 2:p=b
s=3
return A.l(l.d.M(m.a.a,J.eo(p)),$async$$0)
case 3:o=b
l=l.d
h=m
s=4
return A.l(l.I(o,l.d.b),$async$$0)
case 4:h.a=b;++n.a
s=5
return A.l(q.d.$0(),$async$$0)
case 5:return A.C(null,r)}})
return A.D($async$$0,r)},
$S:2}
A.W.prototype={
ai(){return"CryptorError."+this.b}}
A.cR.prototype={}
A.aj.prototype={
gb4(){if(this.b==null)return!1
return this.r},
Y(a,b,c,d,e,f){return this.bg(a,b,c,d,e,f)},
bf(a,b,c,d,e){return this.Y(null,a,b,c,d,e)},
bg(a,b,c,d,e,f){var s=0,r=A.E(t.H),q=this,p,o,n,m
var $async$Y=A.F(function(g,h){if(g===1)return A.B(h,r)
for(;;)switch(s){case 0:m=$.r()
m.h(B.e,"setupTransform "+c+" kind "+b,null,null)
q.f=b
if(a!=null){m.h(B.e,"setting codec on cryptor to "+a,null,null)
q.d=a}m=t.N
p=new v.G.TransformStream(A.bM(A.e(A.h(["transform",A.fw(new A.cQ(q,c))],m,t.g))))
try{d.pipeThrough(p).pipeTo(f)}catch(l){o=A.H(l)
$.r().h(B.c,"e "+J.P(o),null,null)
if(q.w!==B.q){q.w=B.q
q.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",q.b,"state","internalError","error","Internal error: "+J.P(o)],m,t.T)))}}q.c=e
return A.C(null,r)}})
return A.D($async$Y,r)},
aG(a,b){var s,r,q,p,o=null,n=a.data,m="",l=A.G(n,0,o)
if("type" in a){m=a.type
$.r().h(B.b,"frameType: "+m,o,o)}if(b!=null&&b.toLowerCase()==="h264"){s=A.ja(l)
for(n=s.length,r=0;r<s.length;s.length===n||(0,A.b0)(s),++r){q=s[r]
p=l[q]&31
switch(p){case 5:case 1:n=q+2
$.r().h(B.b,"unEncryptedBytes NALU of type "+p+", offset "+n,o,o)
return n
default:$.r().h(B.b,"skipping NALU of type "+p,o,o)
break}}throw A.c(A.X("Could not find NALU"))}switch(m){case"key":return 10
case"delta":return 3
case"audio":return 1
default:return 0}},
b8(a){var s,r,q,p,o
new Uint8Array(0)
s=a.data
r=A.G(s,0,null)
if("type" in a){q=a.type
$.r().h(B.b,"frameType: "+q,null,null)}else q=""
p=a.getMetadata().synchronizationSource
if("rtpTimestamp" in a.getMetadata())o=J.hb(a.getMetadata().rtpTimestamp)
else o="timestamp" in a?A.aU(A.fs(a.timestamp)):0
return new A.cR(q,p,o,r)},
aA(a,b,c){a.data=t.a.a(B.d.gG(c.aE()))
b.enqueue(a)},
a9(a,b){return this.bY(a,b)},
bY(a6,a7){var s=0,r=A.E(t.H),q,p=2,o=[],n=this,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5
var $async$a9=A.F(function(a8,a9){if(a8===1){o.push(a9)
s=p}for(;;)switch(s){case 0:p=4
d=!0
if(n.gb4()){c=a6.data
if(!(c.byteLength===0)){d=a6.data
d=d.byteLength===0}}if(d){if(n.e.d.r){s=1
break}a7.enqueue(a6)
s=1
break}m=n.b8(a6)
d=$.r()
d.h(B.j,"encodeFunction: buffer "+m.d.length+", synchronizationSource "+m.b+" frameType "+m.a,null,null)
c=n.e.J(n.x)
l=c==null?null:c.b
k=n.x
if(l==null){if(n.w!==B.o){n.w=B.o
d=n.b
c=n.c
b=n.f
b===$&&A.ag()
n.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",d,"trackId",c,"kind",b,"state","missingKey","error","Missing key for track "+c],t.N,t.T)))}s=1
break}c=n.f
c===$&&A.ag()
j=c==="video"?n.aG(a6,n.d):1
b=m.b
a=m.c
a0=new DataView(new ArrayBuffer(12))
c=n.a
if(c.i(0,b)==null)c.t(0,b,$.em().aD(65535))
a1=c.i(0,b)
if(a1==null)a1=0
a0.setUint32(0,b,!1)
a0.setUint32(4,a,!1)
a0.setUint32(8,a-B.f.ad(a1,65535),!1)
c.t(0,b,a1+1)
i=J.en(B.r.gG(a0))
h=new DataView(new ArrayBuffer(2))
c=h
c.$flags&2&&A.Y(c,6)
J.eR(c,0,12)
c=h
c.$flags&2&&A.Y(c,6)
J.eR(c,1,k)
c=n.y
b=c.crypto.subtle
a=t.N
a2=A.e(A.h(["name","AES-GCM","iv",i,"additionalData",B.d.v(m.d,0,j)],a,t.K))
if(a2==null)a2=A.ab(a2)
a5=t.a
s=7
return A.l(A.a5(b.encrypt(a2,l,B.d.v(m.d,j,m.d.length)),t.X),$async$a9)
case 7:g=a5.a(a9)
d.h(B.b,"encodeFunction: encrypted buffer: "+m.d.length+", cipherText: "+A.G(g,0,null).length,null,null)
b=$.cz()
f=new A.bx(b)
J.b1(f,new Uint8Array(A.ac(B.d.v(m.d,0,j))))
J.b1(f,A.G(g,0,null))
J.b1(f,i)
J.b1(f,J.en(J.eo(h)))
n.aA(a6,a7,f)
if(n.w!==B.h){n.w=B.h
c.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",n.b,"trackId",n.c,"kind",n.f,"state","ok","error","encryption ok"],a,t.T)))}d.h(B.b,"encodeFunction[CryptorError.kOk]: frame enqueued kind "+n.f+",codec "+A.b(n.d)+" headerLength: "+A.b(j)+",  timestamp: "+m.c+", ssrc: "+m.b+", data length: "+m.d.length+", encrypted length: "+f.aE().length+", iv "+A.b(i),null,null)
p=2
s=6
break
case 4:p=3
a4=o.pop()
e=A.H(a4)
$.r().h(B.c,"encodeFunction encrypt: e "+J.P(e),null,null)
if(n.w!==B.y){n.w=B.y
d=n.b
c=n.c
b=n.f
b===$&&A.ag()
n.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",d,"trackId",c,"kind",b,"state","encryptError","error",J.P(e)],t.N,t.T)))}s=6
break
case 3:s=2
break
case 6:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$a9,r)},
S(a,b){return this.bT(a,b)},
bT(a9,b0){var s=0,r=A.E(t.H),q,p=2,o=[],n=this,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8
var $async$S=A.F(function(b1,b2){if(b1===1){o.push(b2)
s=p}for(;;)switch(s){case 0:a5={}
a6=n.b8(a9)
a5.a=0
c=$.r()
c.h(B.j,"decodeFunction: frame lenght "+a6.d.length,null,null)
a5.b=a5.c=null
a5.d=n.x
if(!n.gb4()||a6.d.length===0){n.z.b9()
if(n.e.d.r){s=1
break}c.h(B.j,"enqueing empty frame",null,null)
b0.enqueue(a9)
c.h(B.b,"enqueing silent frame",null,null)
s=1
break}b=n.e.d.e
if(b!=null){a=a6.d
a0=b.length
a1=a0+1
if(a.length>a1){a2=B.d.v(a6.d,a6.d.length-a0-1,a6.d.length-1)
c.h(B.b,"magicBytesBuffer "+A.b(a2)+", magicBytes "+A.b(b),null,null)
a=n.z
if(A.cY(a2,"[","]")===A.cY(b,"[","]")){++a.a
if(a.b==null)a.b=Date.now()
a.c=Date.now()
if(a.a<100)if(a.b!=null){a5=Date.now()
a=a.b
a.toString
a=a5-a<2000
a5=a}else a5=!0
else a5=!1
if(a5){c.h(B.b,"ecodeFunction: skip uncrypted frame, type "+B.d.aK(a6.d,a6.d.length-1)[0],null,null)
e=new A.bx($.cz())
e.b_(0,new Uint8Array(A.ac(B.d.v(a6.d,0,a6.d.length-a1))))
n.aA(a9,b0,e)
c.h(B.j,"ecodeFunction: enqueing silent frame",null,null)
b0.enqueue(a9)}else c.h(B.b,"ecodeFunction: SIF limit reached, dropping frame",null,null)
c.h(B.b,"ecodeFunction: enqueing silent frame",null,null)
b0.enqueue(a9)
s=1
break}else a.b9()}}p=4
b={}
a=n.f
a===$&&A.ag()
m=a==="video"?n.aG(a9,n.d):1
l=B.d.aK(a6.d,a6.d.length-2)
k=J.eQ(l,0)
j=J.eQ(l,1)
i=B.d.v(a6.d,a6.d.length-k-2,a6.d.length-2)
a3=a5.b=n.e.J(j)
a5.d=j
c.h(B.b,"decodeFunction: start decrypting frame headerLength "+A.b(m)+" "+a6.d.length+" frameTrailer "+A.b(l)+", ivLength "+A.b(k)+", keyIndex "+A.b(j)+", iv "+A.b(i),null,null)
if(a3==null||!n.e.c){if(n.w!==B.o){n.w=B.o
a5=n.b
c=n.c
n.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",a5,"trackId",c,"kind",n.f,"state","missingKey","error","Missing key for track "+c],t.N,t.T)))}s=1
break}b.a=a3
h=new A.cN(a5,b,n,i,a6,m,k)
g=new A.cO(a5,b,n,h)
p=8
s=11
return A.l(h.$0(),$async$S)
case 11:p=4
s=10
break
case 8:p=7
a7=o.pop()
f=A.H(a7)
n.w=B.q
c=$.r()
c.h(B.b,"decodeFunction: kInternalError catch "+A.b(f),null,null)
s=12
return A.l(g.$0(),$async$S)
case 12:s=10
break
case 7:s=4
break
case 10:b=a5.c
if(b==null){a5=A.X(u.r)
throw A.c(a5)}a=n.e
a.r=0
a.c=!0
c.h(B.b,u.f+a6.d.length+", decrypted: "+A.G(b,0,null).length,null,null)
b=$.cz()
e=new A.bx(b)
J.b1(e,new Uint8Array(A.ac(B.d.v(a6.d,0,m))))
a5=a5.c
a5.toString
J.b1(e,A.G(a5,0,null))
n.aA(a9,b0,e)
if(n.w!==B.h){n.w=B.h
n.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",n.b,"trackId",n.c,"kind",n.f,"state","ok","error","decryption ok"],t.N,t.T)))}c.h(B.j,"decodeFunction[CryptorError.kOk]: decryption success kind "+n.f+", headerLength: "+A.b(m)+", timestamp: "+a6.c+", ssrc: "+a6.b+", data length: "+a6.d.length+", decrypted length: "+e.aE().length+", keyindex "+A.b(j)+" iv "+A.b(i),null,null)
p=2
s=6
break
case 4:p=3
a8=o.pop()
d=A.H(a8)
if(n.w!==B.x){n.w=B.x
a5=n.b
c=n.c
b=n.f
b===$&&A.ag()
n.y.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",a5,"trackId",c,"kind",b,"state","decryptError","error",J.P(d)],t.N,t.T)))}n.e.b3()
s=6
break
case 3:s=2
break
case 6:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$S,r)}}
A.cQ.prototype={
$2(a,b){var s=this.a
return A.hm((this.b==="encode"?s.gbX():s.gbS()).$2(a,b).cg(new A.cP(),t.P))},
$S:23}
A.cP.prototype={
$1(a){return null},
$S:24}
A.cN.prototype={
$0(){var s=0,r=A.E(t.H),q=this,p,o,n,m,l,k,j,i,h,g,f
var $async$$0=A.F(function(a,b){if(a===1)return A.B(b,r)
for(;;)switch(s){case 0:n=q.c
m=n.y
l=m.crypto.subtle
k=q.e
j=k.d
i=q.f
h=t.N
g=A.e(A.h(["name","AES-GCM","iv",q.d,"additionalData",B.d.v(j,0,i)],h,t.K))
if(g==null)g=A.ab(g)
p=q.b
f=t.a
s=2
return A.l(A.a5(l.decrypt(g,p.a.b,B.d.v(j,i,j.length-q.r-2)),t.X),$async$$0)
case 2:o=f.a(b)
j=q.a
j.c=o
i=$.r()
i.h(B.b,u.D+A.G(o,0,null).length,null,null)
l=j.c
if(l==null)throw A.c(A.X("[decryptFrameInternal] could not decrypt"))
i.h(B.b,u.D+A.G(l,0,null).length,null,null)
s=p.a!==j.b?3:4
break
case 3:i.h(B.j,u.E,null,null)
s=5
return A.l(n.e.K(p.a,j.d),$async$$0)
case 5:case 4:l=n.w
if(l!==B.h&&l!==B.z&&j.a>0){i.h(B.b,"decodeFunction::decryptFrameInternal: KeyRatcheted: ssrc "+k.b+" timestamp "+k.c+" ratchetCount "+j.a+"  participantId: "+A.b(n.b),null,null)
i.h(B.b,"decodeFunction::decryptFrameInternal: ratchetKey: lastError != CryptorError.kKeyRatcheted, reset state to kKeyRatcheted",null,null)
n.w=B.z
l=n.b
k=n.c
n=n.f
n===$&&A.ag()
m.postMessage(A.e(A.h(["type","cryptorState","msgType","event","participantId",l,"trackId",k,"kind",n,"state","keyRatcheted","error","Key ratcheted ok"],h,t.T)))}return A.C(null,r)}})
return A.D($async$$0,r)},
$S:2}
A.cO.prototype={
$0(){var s=0,r=A.E(t.H),q=this,p,o,n,m,l,k,j,i,h
var $async$$0=A.F(function(a,b){if(a===1)return A.B(b,r)
for(;;)switch(s){case 0:n=q.a
m=n.a
l=q.c
k=l.e
j=k.d
i=j.c
if(m>=i||i<=0)throw A.c(A.X(u.u))
m=q.b
s=2
return A.l(k.L(m.a.a,j.b),$async$$0)
case 2:p=b
s=3
return A.l(l.e.M(m.a.a,J.eo(p)),$async$$0)
case 3:o=b
l=l.e
h=m
s=4
return A.l(l.I(o,l.d.b),$async$$0)
case 4:h.a=b;++n.a
s=5
return A.l(q.d.$0(),$async$$0)
case 5:return A.C(null,r)}})
return A.D($async$$0,r)},
$S:2}
A.c1.prototype={
ai(){return"KeyDerivationAlgorithm."+this.b}}
A.d_.prototype={
j(a){var s=this
return"KeyOptions{sharedKey: "+s.a+", ratchetWindowSize: "+s.c+", failureTolerance: "+s.d+", uncryptedMagicBytes: "+A.b(s.e)+", ratchetSalt: "+A.b(s.b)+"}"}}
A.c2.prototype={
F(a){var s,r,q=this,p=q.c
if(p.a)return q.X()
s=q.d
r=s.i(0,a)
if(r==null){r=A.f4(p,a,q.a)
p=q.f
if(p.length!==0)r.bc(p)
s.t(0,a,r)}return r},
X(){var s=this,r=s.e
return r==null?s.e=A.f4(s.c,"shared-key",s.a):r}}
A.bc.prototype={}
A.cd.prototype={
b3(){var s=this,r=s.d.d
if(r<0)return
if(++s.r>r){$.r().h(B.c,"key for "+s.f+" is being marked as invalid",null,null)
s.c=!1}},
V(a){return this.c0(a)},
c0(a){var s=0,r=A.E(t.D),q,p=2,o=[],n=this,m,l,k,j,i,h,g
var $async$V=A.F(function(b,c){if(b===1){o.push(c)
s=p}for(;;)switch(s){case 0:j=n.J(a)
i=j==null?null:j.a
if(i==null){q=null
s=1
break}p=4
g=t.a
s=7
return A.l(A.a5(n.e.crypto.subtle.exportKey("raw",i),t.X),$async$V)
case 7:m=g.a(c)
j=A.G(m,0,null)
q=j
s=1
break
p=2
s=6
break
case 4:p=3
h=o.pop()
l=A.H(h)
$.r().h(B.c,"exportKey: "+A.b(l),null,null)
q=null
s=1
break
s=6
break
case 3:s=2
break
case 6:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$V,r)},
D(a){return this.ca(a)},
ca(a){var s=0,r=A.E(t.D),q,p=this,o,n,m,l
var $async$D=A.F(function(b,c){if(b===1)return A.B(c,r)
for(;;)switch(s){case 0:m=p.J(a)
l=m==null?null:m.a
if(l==null){q=null
s=1
break}m=p.d.b
s=3
return A.l(p.L(l,m),$async$D)
case 3:o=c
s=5
return A.l(p.M(l,B.d.gG(o)),$async$D)
case 5:s=4
return A.l(p.I(c,m),$async$D)
case 4:n=c
s=6
return A.l(p.K(n,a==null?p.a:a),$async$D)
case 6:q=o
s=1
break
case 1:return A.C(q,r)}})
return A.D($async$D,r)},
M(a,b){return this.cb(a,b)},
cb(a,b){var s=0,r=A.E(t.m),q,p=this
var $async$M=A.F(function(c,d){if(c===1)return A.B(d,r)
for(;;)switch(s){case 0:s=3
return A.l(A.a5(A.eF(p.e.crypto.subtle,"importKey",["raw",t.a.a(b),a.algorithm.name,!1,t.c.a(A.e(A.I(["deriveBits","deriveKey"],t.s)))]),t.m),$async$M)
case 3:q=d
s=1
break
case 1:return A.C(q,r)}})
return A.D($async$M,r)},
J(a){var s=this.b
s===$&&A.ag()
return s[a==null?this.a:a]},
C(a,b){return this.bd(a,b)},
bc(a){return this.C(a,0)},
bd(a,b){var s=0,r=A.E(t.H),q=this,p,o,n,m
var $async$C=A.F(function(c,d){if(c===1)return A.B(d,r)
for(;;)switch(s){case 0:p=q.e.crypto.subtle
o=q.d
n=o.w===B.p?"PBKDF2":"HKDF"
m=t.N
m=A.e(A.h(["name",n],m,m))
if(m==null)m=A.ab(m)
s=4
return A.l(A.a5(A.eF(p,"importKey",["raw",a,m,!1,t.c.a(A.e(A.I(["deriveBits","deriveKey"],t.s)))]),t.m),$async$C)
case 4:s=3
return A.l(q.I(d,o.b),$async$C)
case 3:s=2
return A.l(q.K(d,b),$async$C)
case 2:q.r=0
q.c=!0
return A.C(null,r)}})
return A.D($async$C,r)},
K(a,b){return this.be(a,b)},
be(a,b){var s=0,r=A.E(t.H),q=this,p
var $async$K=A.F(function(c,d){if(c===1)return A.B(d,r)
for(;;)switch(s){case 0:$.r().h(B.a,"setKeySetFromMaterial: set new key, index: "+b,null,null)
if(b>=0){p=q.b
p===$&&A.ag()
q.a=B.f.ad(b,p.length)}p=q.b
p===$&&A.ag()
p[q.a]=a
return A.C(null,r)}})
return A.D($async$K,r)},
I(a,b){return this.bV(a,b)},
bV(a,b){var s=0,r=A.E(t.h),q,p=this,o,n,m,l,k,j,i
var $async$I=A.F(function(c,d){if(c===1)return A.B(d,r)
for(;;)switch(s){case 0:n=A.fK(A.k(a.algorithm.name),b)
m=p.e.crypto.subtle
l=A.e(n)
if(l==null)l=A.ab(l)
o=A.e(A.h(["name","AES-GCM","length",128],t.N,t.K))
if(o==null)o=A.ab(o)
k=A
j=a
i=A
s=3
return A.l(A.a5(A.eF(m,"deriveKey",[l,a,o,!1,t.c.a(A.e(A.I(["encrypt","decrypt"],t.s)))]),t.X),$async$I)
case 3:q=new k.bc(j,i.bM(d))
s=1
break
case 1:return A.C(q,r)}})
return A.D($async$I,r)},
L(a,b){return this.c9(a,b)},
c9(a,b){var s=0,r=A.E(t.p),q,p=this,o,n,m,l
var $async$L=A.F(function(c,d){if(c===1)return A.B(d,r)
for(;;)switch(s){case 0:o=A.fK(p.d.w===B.p?"PBKDF2":"HKDF",b)
n=p.e.crypto.subtle
m=A.e(o)
if(m==null)m=A.ab(m)
l=A
s=3
return A.l(A.a5(n.deriveBits(m,a,256),t.a),$async$L)
case 3:q=l.G(d,0,null)
s=1
break
case 1:return A.C(q,r)}})
return A.D($async$L,r)}}
A.d7.prototype={
b9(){var s=this
if(s.b==null)return
if(++s.d>s.a||Date.now()-s.c>2000)s.ba()},
ba(){this.a=this.d=0
this.b=null}}
A.e_.prototype={
$1(a){return a.c===this.a},
$S:1}
A.dU.prototype={
$1(a){return a.c===this.a},
$S:10}
A.ej.prototype={
$1(a){return a.c===this.a},
$S:1}
A.ek.prototype={
$1(a){return a.c===this.a},
$S:10}
A.eb.prototype={
$1(a){A.jo("["+a.d+"] "+a.a.a+": "+a.b)},
$S:25}
A.ec.prototype={
$1(a){var s,r,q,p,o,n,m,l,k,j,i,h=null,g=$.r()
g.h(B.e,"Got onrtctransform event",h,h)
s=a.transformer
s.handled=!0
r=A.bM(s.options)
q=A.k(r.kind)
p=A.k(r.participantId)
o=A.k(r.trackId)
n=A.eB(r.codec)
m=A.k(r.msgType)
l=A.k(r.keyProviderId)
k=$.a4.i(0,l)
if(k==null){g.h(B.c,"KeyProvider not found for "+l,h,h)
return}j=A.fN(p,o,k)
g=s.readable
i=s.writable
j.Y(n==null?h:n,q,m,g,o,i)},
$S:11}
A.ee.prototype={
$1(a){return this.bb(a)},
bb(d3){var s=0,r=A.E(t.P),q,p=2,o=[],n,m,l,k,j,i,h,g,f,e,d,c,b,a,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0,c1,c2,c3,c4,c5,c6,c7,c8,c9,d0,d1,d2
var $async$$1=A.F(function(d4,d5){if(d4===1){o.push(d5)
s=p}for(;;)switch(s){case 0:c7=t.f.a(A.fJ(d3.data))
c8=c7.i(0,"msgType")
c9=A.eB(c7.i(0,"msgId"))
d0=$.r()
d0.h(B.a,"Got message "+A.b(c8)+", msgId "+A.b(c9),null,null)
case 3:switch(c8){case"keyProviderInit":s=5
break
case"keyProviderDispose":s=6
break
case"enable":s=7
break
case"decode":s=8
break
case"encode":s=9
break
case"removeTransform":s=10
break
case"setKey":s=11
break
case"setSharedKey":s=12
break
case"ratchetKey":s=13
break
case"ratchetSharedKey":s=14
break
case"setKeyIndex":s=15
break
case"exportKey":s=16
break
case"exportSharedKey":s=17
break
case"setSifTrailer":s=18
break
case"updateCodec":s=19
break
case"dispose":s=20
break
case"dataCryptorEncrypt":s=21
break
case"dataCryptorDecrypt":s=22
break
case"dataCryptorDispose":s=23
break
default:s=24
break}break
case 5:a0=c7.i(0,"keyOptions")
a1=A.k(c7.i(0,"keyProviderId"))
a2=J.dV(a0)
a3=a2.i(a0,"sharedKey")
a4=new Uint8Array(A.ac(B.m.H(A.k(a2.i(a0,"ratchetSalt")))))
a5=a2.i(a0,"ratchetWindowSize")
a6=a2.i(a0,"failureTolerance")
if(a6==null)a6=-1
a7=a2.i(a0,"uncryptedMagicBytes")!=null?new Uint8Array(A.ac(B.m.H(A.k(a2.i(a0,"uncryptedMagicBytes"))))):null
a8=a2.i(a0,"keyRingSize")
if(a8==null)a8=16
a9=a2.i(a0,"discardFrameWhenCryptorNotReady")
if(a9==null)a9=!1
b0=new A.d_(a3,a4,a5,a6,a7,a8,a9,A.je(a2.i(a0,"keyDerivationAlgorithm")))
d0.h(B.a,"Init with keyProviderOptions:\n "+b0.j(0),null,null)
d0=v.G
a2=d0.self
a9=t.N
a3=new Uint8Array(0)
$.a4.t(0,a1,new A.c2(a2,b0,A.bf(a9,t.F),a3))
d0.self.postMessage(A.e(A.h(["type","init","msgId",c9,"msgType","response"],a9,t.T)))
s=4
break
case 6:a1=A.k(c7.i(0,"keyProviderId"))
d0.h(B.a,"Dispose keyProvider "+a1,null,null)
$.a4.cc(0,a1)
v.G.self.postMessage(A.e(A.h(["type","dispose","msgId",c9,"msgType","response"],t.N,t.T)))
s=4
break
case 7:b1=A.eA(c7.i(0,"enabled"))
b2=A.k(c7.i(0,"trackId"))
a2=$.aB
a3=A.aT(a2).k("aq<1>")
b3=A.f_(new A.aq(a2,new A.e5(b2),a3),a3.k("d.E"))
for(a2=b3.length,a3=""+b1,a4="Set enable "+a3+" for trackId ",a5="setEnabled["+a3+u.h,b4=0;b4<b3.length;b3.length===a2||(0,A.b0)(b3),++b4){k=b3[b4]
d0.h(B.a,a4+k.c,null,null)
if(k.w!==B.h){d0.h(B.e,a5,null,null)
k.w=B.l}d0.h(B.a,"setEnabled for "+A.b(k.b)+", enabled: "+a3,null,null)
k.r=b1}v.G.self.postMessage(A.e(A.h(["type","cryptorEnabled","enable",b1,"msgId",c9,"msgType","response"],t.N,t.X)))
s=4
break
case 8:case 9:b5=c7.i(0,"kind")
b6=A.eA(c7.i(0,"exist"))
n=A.k(c7.i(0,"participantId"))
b2=c7.i(0,"trackId")
b7=A.bM(c7.i(0,"readableStream"))
b8=A.bM(c7.i(0,"writableStream"))
a1=A.k(c7.i(0,"keyProviderId"))
d0.h(B.a,"SetupTransform for kind "+A.b(b5)+", trackId "+A.b(b2)+", participantId "+n+", "+J.ep(b7).j(0)+" "+J.ep(b8).j(0)+"}",null,null)
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","cryptorSetup","participantId",n,"trackId",b2,"exist",b6,"operation",c8,"error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.z)))
s=1
break}k=A.fN(n,b2,b9)
s=25
return A.l(k.bf(b5,c8,b7,b2,b8),$async$$1)
case 25:v.G.self.postMessage(A.e(A.h(["type","cryptorSetup","participantId",n,"trackId",b2,"exist",b6,"operation",c8,"msgId",c9,"msgType","response"],t.N,t.z)))
k.w=B.l
s=4
break
case 10:b2=A.k(c7.i(0,"trackId"))
d0.h(B.a,"Removing trackId "+b2,null,null)
A.js(b2)
v.G.self.postMessage(A.e(A.h(["type","cryptorRemoved","trackId",b2,"msgId",c9,"msgType","response"],t.N,t.T)))
s=4
break
case 11:case 12:c0=new Uint8Array(A.ac(B.m.H(A.k(c7.i(0,"key")))))
e=A.aU(c7.i(0,"keyIndex"))
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","setKey","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}a2=b9.c.a
a3=""+e
s=a2?26:28
break
case 26:d0.h(B.a,"Set SharedKey keyIndex "+a3,null,null)
d0.h(B.e,"setting shared key",null,null)
b9.f=c0
b9.X().C(c0,e)
s=27
break
case 28:n=A.k(c7.i(0,"participantId"))
d0.h(B.a,"Set key for participant "+n+", keyIndex "+a3,null,null)
s=29
return A.l(b9.F(n).C(c0,e),$async$$1)
case 29:case 27:v.G.self.postMessage(A.e(A.h(["type","setKey","participantId",c7.i(0,"participantId"),"sharedKey",a2,"keyIndex",e,"msgId",c9,"msgType","response"],t.N,t.z)))
s=4
break
case 13:case 14:e=c7.i(0,"keyIndex")
n=A.k(c7.i(0,"participantId"))
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","setKey","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}a2=b9.c.a
s=a2?30:32
break
case 30:d0.h(B.a,"RatchetKey for SharedKey, keyIndex "+A.b(e),null,null)
s=33
return A.l(b9.X().D(e),$async$$1)
case 33:c1=d5
s=31
break
case 32:d0.h(B.a,"RatchetKey for participant "+n+", keyIndex "+A.b(e),null,null)
s=34
return A.l(b9.F(n).D(e),$async$$1)
case 34:c1=d5
case 31:d0=v.G.self
a3=c1!=null?B.u.H(c1):""
d0.postMessage(A.e(A.h(["type","ratchetKey","sharedKey",a2,"participantId",n,"newKey",a3,"keyIndex",e,"msgId",c9,"msgType","response"],t.N,t.z)))
s=4
break
case 15:e=c7.i(0,"index")
b2=A.k(c7.i(0,"trackId"))
d0.h(B.a,"Setup key index for track "+b2,null,null)
a2=$.aB
a3=A.aT(a2).k("aq<1>")
b3=A.f_(new A.aq(a2,new A.e6(b2),a3),a3.k("d.E"))
for(a2=b3.length,b4=0;b4<b3.length;b3.length===a2||(0,A.b0)(b3),++b4){c2=b3[b4]
d0.h(B.a,"Set keyIndex for trackId "+c2.c,null,null)
if(c2.w!==B.h){d0.h(B.e,"setKeyIndex: lastError != CryptorError.kOk, reset state to kNew",null,null)
c2.w=B.l}d0.h(B.a,"setKeyIndex for "+A.b(c2.b)+", newIndex: "+A.b(e),null,null)
c2.x=e}v.G.self.postMessage(A.e(A.h(["type","setKeyIndex","keyIndex",e,"msgId",c9,"msgType","response"],t.N,t.z)))
s=4
break
case 16:case 17:e=A.aU(c7.i(0,"keyIndex"))
n=A.k(c7.i(0,"participantId"))
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","setKey","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}a2=""+e
s=b9.c.a?35:37
break
case 35:d0.h(B.a,"Export SharedKey keyIndex "+a2,null,null)
s=38
return A.l(b9.X().V(e),$async$$1)
case 38:c0=d5
s=36
break
case 37:d0.h(B.a,"Export key for participant "+n+", keyIndex "+a2,null,null)
s=39
return A.l(b9.F(n).V(e),$async$$1)
case 39:c0=d5
case 36:d0=v.G.self
a2=c0!=null?B.u.H(c0):""
d0.postMessage(A.e(A.h(["type","exportKey","participantId",n,"keyIndex",e,"exportedKey",a2,"msgId",c9,"msgType","response"],t.N,t.X)))
s=4
break
case 18:c3=new Uint8Array(A.ac(B.m.H(A.k(c7.i(0,"sifTrailer")))))
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","setKey","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}b9.c.e=c3
d0.h(B.a,"SetSifTrailer = "+A.b(c3),null,null)
for(a2=$.aB,a3=a2.length,b4=0;b4<a2.length;a2.length===a3||(0,A.b0)(a2),++b4){c2=a2[b4]
d0.h(B.a,"setSifTrailer for "+A.b(c2.b)+", magicBytes: "+A.b(c3),null,null)
c2.e.d.e=c3}v.G.self.postMessage(A.e(A.h(["type","setSifTrailer","msgId",c9,"msgType","response"],t.N,t.T)))
s=4
break
case 19:c4=A.k(c7.i(0,"codec"))
b2=A.k(c7.i(0,"trackId"))
d0.h(B.a,"Update codec for trackId "+b2+", codec "+c4,null,null)
k=A.ak($.aB,new A.e7(b2))
if(k!=null){if(k.w!==B.h){d0.h(B.e,"updateCodec["+c4+u.h,null,null)
k.w=B.l}d0.h(B.a,"updateCodec for "+A.b(k.b)+", codec: "+c4,null,null)
k.d=c4}v.G.self.postMessage(A.e(A.h(["type","updateCodec","msgId",c9,"msgType","response"],t.N,t.T)))
s=4
break
case 20:b2=A.k(c7.i(0,"trackId"))
d0.h(B.a,"Dispose for trackId "+b2,null,null)
k=A.ak($.aB,new A.e8(b2))
d0=v.G
a2=t.N
a3=t.T
if(k!=null){k.w=B.M
d0.self.postMessage(A.e(A.h(["type","cryptorDispose","participantId",k.b,"trackId",b2,"msgId",c9,"msgType","response"],a2,a3)))}else d0.self.postMessage(A.e(A.h(["type","cryptorDispose","error","cryptor not found","msgId",c9,"msgType","response"],a2,a3)))
s=4
break
case 21:n=A.k(c7.i(0,"participantId"))
m=t.p.a(c7.i(0,"data"))
e=A.aU(c7.i(0,"keyIndex"))
l=A.k(c7.i(0,"dataCryptorId"))
c5=A.k(c7.i(0,"algorithm"))
if(A.ak(B.B,new A.e9(c5))==null){v.G.self.postMessage(A.e(A.h(["type","dataCryptorEncrypt","error","algorithm not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}d0.h(B.a,"Encrypt for dataCryptorId "+A.b(l)+", participantId "+A.b(n)+", keyIndex "+e+", data length "+J.b2(m)+", algorithm "+c5,null,null)
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","dataCryptorEncrypt","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}k=A.fL(n,l,b9)
p=41
s=44
return A.l(k.aa(k.d,m),$async$$1)
case 44:j=d5
v.G.self.postMessage(A.e(A.h(["type","dataCryptorEncrypt","participantId",n,"dataCryptorId",l,"data",j.a,"keyIndex",j.b,"iv",j.c,"msgId",c9,"msgType","response"],t.N,t.X)))
p=2
s=43
break
case 41:p=40
d1=o.pop()
i=A.H(d1)
$.r().h(B.c,"Error encrypting data: "+A.b(i),null,null)
d0=v.G.self
a2=A.e(A.h(["type","dataCryptorEncrypt","error",J.P(i),"msgId",c9,"msgType","response"],t.N,t.T))
d0.postMessage(a2)
s=43
break
case 40:s=2
break
case 43:s=4
break
case 22:h=A.k(c7.i(0,"participantId"))
a2=t.p
g=a2.a(c7.i(0,"data"))
f=a2.a(c7.i(0,"iv"))
e=A.aU(c7.i(0,"keyIndex"))
d=A.k(c7.i(0,"dataCryptorId"))
c5=A.k(c7.i(0,"algorithm"))
if(A.ak(B.B,new A.ea(c5))==null){v.G.self.postMessage(A.e(A.h(["type","dataCryptorDecrypt","error","algorithm not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}d0.h(B.a,"Decrypt for dataCryptorId "+A.b(d)+", participantId "+A.b(h)+", keyIndex "+A.b(e)+", data length "+J.b2(g)+", algorithm "+c5,null,null)
a1=A.k(c7.i(0,"keyProviderId"))
b9=$.a4.i(0,a1)
if(b9==null){d0.h(B.c,"KeyProvider not found for "+a1,null,null)
v.G.self.postMessage(A.e(A.h(["type","dataCryptorDecrypt","error","KeyProvider not found","msgId",c9,"msgType","response"],t.N,t.T)))
s=1
break}c=A.fL(h,d,b9)
p=46
s=49
return A.l(c.T(c.d,new A.b6(g,e,f)),$async$$1)
case 49:b=d5
v.G.self.postMessage(A.e(A.h(["type","dataCryptorDecrypt","participantId",h,"dataCryptorId",d,"data",b,"msgId",c9,"msgType","response"],t.N,t.X)))
p=2
s=48
break
case 46:p=45
d2=o.pop()
a=A.H(d2)
$.r().h(B.c,"Error decrypting data: "+A.b(a),null,null)
d0=v.G.self
a2=A.e(A.h(["type","dataCryptorDecrypt","error",J.P(a),"msgId",c9,"msgType","response"],t.N,t.T))
d0.postMessage(a2)
s=48
break
case 45:s=2
break
case 48:s=4
break
case 23:l=A.k(c7.i(0,"dataCryptorId"))
d0.h(B.a,"Dispose for dataCryptorId "+l,null,null)
A.jt(l)
v.G.self.postMessage(A.e(A.h(["type","dataCryptorDispose","dataCryptorId",l,"msgId",c9,"msgType","response"],t.N,t.T)))
s=4
break
case 24:d0.h(B.c,"Unknown message kind "+c7.j(0),null,null)
case 4:case 1:return A.C(q,r)
case 2:return A.B(o.at(-1),r)}})
return A.D($async$$1,r)},
$S:26}
A.e5.prototype={
$1(a){return a.c===this.a},
$S:1}
A.e6.prototype={
$1(a){return a.c===this.a},
$S:1}
A.e7.prototype={
$1(a){return a.c===this.a},
$S:1}
A.e8.prototype={
$1(a){return a.c===this.a},
$S:1}
A.e9.prototype={
$1(a){return a.b===this.a},
$S:12}
A.ea.prototype={
$1(a){return a.b===this.a},
$S:12}
A.ed.prototype={
$1(a){this.a.$1(a)},
$S:11}
A.a7.prototype={
E(a,b){if(b==null)return!1
return b instanceof A.a7&&this.b===b.b},
gq(a){return this.b},
j(a){return this.a}}
A.aH.prototype={
j(a){return"["+this.a.a+"] "+this.d+": "+this.b}}
A.aI.prototype={
gb5(){var s=this.b,r=s==null?null:s.a.length!==0,q=this.a
return r===!0?s.gb5()+"."+q:q},
gc5(){var s,r
if(this.b==null){s=this.c
s.toString
r=s}else{s=$.cy().c
s.toString
r=s}return r},
h(a,b,c,d){var s,r=this,q=a.b
if(q>=r.gc5().b){if(q>=2000){A.fa()
a.j(0)}q=r.gb5()
Date.now()
$.f1=$.f1+1
s=new A.aH(a,b,q)
if(r.b==null)r.aY(s)
else $.cy().aY(s)}},
aV(){if(this.b==null){var s=this.f
if(s==null)s=this.f=new A.bH(null,null,t.W)
return new A.aP(s,A.av(s).k("aP<1>"))}else return $.cy().aV()},
aY(a){var s=this.f
if(s!=null){if(!s.gam())A.O(s.ae())
s.a5(a)}return null}}
A.d2.prototype={
$0(){var s,r,q,p=this.a
if(B.i.bh(p,"."))A.O(A.Z("name shouldn't start with a '.'",null))
if(B.i.c_(p,"."))A.O(A.Z("name shouldn't end with a '.'",null))
s=B.i.c4(p,".")
if(s===-1)r=p!==""?A.d1(""):null
else{r=A.d1(B.i.Z(p,0,s))
p=B.i.aL(p,s+1)}q=new A.aI(p,r,A.bf(t.N,t.L))
if(r==null)q.c=B.e
else r.d.t(0,p,q)
return q},
$S:27}
A.ah.prototype={
ai(){return"Algorithm."+this.b}};(function aliases(){var s=J.a6.prototype
s.bi=s.j
s=A.aQ.prototype
s.bj=s.ae})();(function installTearOffs(){var s=hunkHelpers._static_1,r=hunkHelpers._static_0,q=hunkHelpers._static_2,p=hunkHelpers._instance_2u,o=hunkHelpers._instance_0u
s(A,"j0","hM",5)
s(A,"j1","hN",5)
s(A,"j2","hO",5)
r(A,"fH","iV",0)
q(A,"j4","iO",8)
r(A,"j3","iN",0)
p(A.x.prototype,"gbq","br",8)
o(A.by.prototype,"gbz","bA",0)
var n
p(n=A.aj.prototype,"gbX","a9",9)
p(n,"gbS","S",9)})();(function inheritance(){var s=hunkHelpers.mixin,r=hunkHelpers.inherit,q=hunkHelpers.inheritMany
r(A.f,null)
q(A.f,[A.es,J.m,A.bp,J.bQ,A.bx,A.t,A.d6,A.d,A.aG,A.c4,A.cl,A.b8,A.dd,A.d5,A.b7,A.bF,A.ai,A.ao,A.d0,A.c3,A.cx,A.U,A.cs,A.dJ,A.dH,A.cm,A.Q,A.aN,A.ar,A.aQ,A.co,A.aR,A.x,A.cn,A.cq,A.cu,A.by,A.cv,A.di,A.ct,A.u,A.bU,A.dq,A.dp,A.bV,A.dr,A.cc,A.bq,A.ds,A.cM,A.w,A.cw,A.ch,A.d4,A.dD,A.b6,A.aD,A.cR,A.aj,A.d_,A.c2,A.bc,A.cd,A.d7,A.a7,A.aH,A.aI])
q(J.m,[J.bZ,J.ba,J.v,J.al,J.am,J.bb,J.aF])
q(J.v,[J.a6,J.y,A.aK,A.bk])
q(J.a6,[J.ce,J.aO,J.J])
r(J.bY,A.bp)
r(J.cZ,J.y)
q(J.bb,[J.b9,J.c_])
q(A.t,[A.bd,A.a2,A.c0,A.ck,A.cg,A.cr,A.bR,A.V,A.br,A.cj,A.ap,A.bT])
q(A.d,[A.i,A.a_,A.aq])
q(A.i,[A.a8,A.be,A.bA])
r(A.b5,A.a_)
r(A.a0,A.a8)
r(A.bn,A.a2)
q(A.ai,[A.cF,A.cG,A.dc,A.e0,A.e2,A.dl,A.dk,A.dN,A.dG,A.dB,A.da,A.cS,A.e4,A.eh,A.ei,A.dS,A.cP,A.e_,A.dU,A.ej,A.ek,A.eb,A.ec,A.ee,A.e5,A.e6,A.e7,A.e8,A.e9,A.ea,A.ed])
q(A.dc,[A.d9,A.b3])
q(A.ao,[A.an,A.bz])
q(A.cG,[A.e1,A.dO,A.dR,A.dC,A.d3,A.cU,A.cT,A.cQ])
r(A.aJ,A.aK)
q(A.bk,[A.bh,A.aL])
q(A.aL,[A.bB,A.bD])
r(A.bC,A.bB)
r(A.bi,A.bC)
r(A.bE,A.bD)
r(A.bj,A.bE)
q(A.bi,[A.c5,A.c6])
q(A.bj,[A.c7,A.c8,A.c9,A.ca,A.cb,A.bl,A.bm])
r(A.bI,A.cr)
q(A.cF,[A.dm,A.dn,A.dI,A.dt,A.dx,A.dw,A.dv,A.du,A.dA,A.dz,A.dy,A.db,A.dF,A.dj,A.dQ,A.cH,A.cI,A.cN,A.cO,A.d2])
r(A.bG,A.aN)
r(A.bv,A.bG)
r(A.aP,A.bv)
r(A.bw,A.ar)
r(A.bu,A.bw)
r(A.bH,A.aQ)
r(A.bt,A.co)
r(A.cp,A.cq)
r(A.aS,A.bz)
q(A.bU,[A.cE,A.cD])
q(A.V,[A.aM,A.bX])
q(A.dr,[A.W,A.c1,A.ah])
s(A.bB,A.u)
s(A.bC,A.b8)
s(A.bD,A.u)
s(A.bE,A.b8)})()
var v={G:typeof self!="undefined"?self:globalThis,typeUniverse:{eC:new Map(),tR:{},eT:{},tPV:{},sEA:[]},mangledGlobalNames:{a:"int",p:"double",fO:"num",a9:"String",ay:"bool",w:"Null",q:"List",f:"Object",bg:"Map",j:"JSObject"},mangledNames:{},types:["~()","ay(aj)","R<~>()","~(@)","f?(f?)","~(~())","w(@)","w()","~(f,M)","R<~>(j,j)","ay(aD)","w(j)","ay(ah)","@(@)","@(@,a9)","@(a9)","w(~())","w(@,M)","~(a,@)","w(f,M)","~(f?,f?)","w(J,J)","f(f,M)","j(j,j)","w(~)","~(aH)","R<w>(j)","aI()"],interceptorsByTag:null,leafTags:null,arrayRti:Symbol("$ti")}
A.i8(v.typeUniverse,JSON.parse('{"J":"a6","ce":"a6","aO":"a6","jy":"aK","bZ":{"m":[],"n":[]},"ba":{"m":[],"w":[],"n":[]},"v":{"m":[],"j":[]},"a6":{"v":[],"m":[],"j":[]},"al":{"m":[]},"am":{"m":[]},"y":{"q":["1"],"v":[],"i":["1"],"m":[],"j":[],"d":["1"]},"bY":{"bp":[]},"cZ":{"y":["1"],"q":["1"],"v":[],"i":["1"],"m":[],"j":[],"d":["1"]},"bb":{"p":[],"m":[]},"b9":{"p":[],"a":[],"m":[],"n":[]},"c_":{"p":[],"m":[],"n":[]},"aF":{"a9":[],"m":[],"n":[]},"bd":{"t":[]},"i":{"d":["1"]},"a8":{"i":["1"],"d":["1"]},"a_":{"d":["2"],"d.E":"2"},"b5":{"a_":["1","2"],"i":["2"],"d":["2"],"d.E":"2"},"a0":{"a8":["2"],"i":["2"],"d":["2"],"d.E":"2","a8.E":"2"},"aq":{"d":["1"],"d.E":"1"},"bn":{"a2":[],"t":[]},"c0":{"t":[]},"ck":{"t":[]},"bF":{"M":[]},"cg":{"t":[]},"an":{"ao":["1","2"],"bg":["1","2"]},"be":{"i":["1"],"d":["1"],"d.E":"1"},"aJ":{"v":[],"m":[],"j":[],"b4":[],"n":[]},"aK":{"v":[],"m":[],"j":[],"b4":[],"n":[]},"bk":{"v":[],"m":[],"j":[]},"cx":{"b4":[]},"bh":{"v":[],"er":[],"m":[],"j":[],"n":[]},"aL":{"K":["1"],"v":[],"m":[],"j":[]},"bi":{"u":["p"],"q":["p"],"K":["p"],"v":[],"i":["p"],"m":[],"j":[],"d":["p"]},"bj":{"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"]},"c5":{"cK":[],"u":["p"],"q":["p"],"K":["p"],"v":[],"i":["p"],"m":[],"j":[],"d":["p"],"n":[],"u.E":"p"},"c6":{"cL":[],"u":["p"],"q":["p"],"K":["p"],"v":[],"i":["p"],"m":[],"j":[],"d":["p"],"n":[],"u.E":"p"},"c7":{"cV":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"c8":{"cW":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"c9":{"cX":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"ca":{"df":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"cb":{"dg":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"bl":{"dh":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"bm":{"ci":[],"u":["a"],"q":["a"],"K":["a"],"v":[],"i":["a"],"m":[],"j":[],"d":["a"],"n":[],"u.E":"a"},"cr":{"t":[]},"bI":{"a2":[],"t":[]},"Q":{"t":[]},"aP":{"aN":["1"]},"bu":{"ar":["1"]},"bH":{"aQ":["1"]},"bt":{"co":["1"]},"x":{"R":["1"]},"bv":{"aN":["1"]},"bw":{"ar":["1"]},"bG":{"aN":["1"]},"bz":{"ao":["1","2"],"bg":["1","2"]},"aS":{"bz":["1","2"],"ao":["1","2"],"bg":["1","2"]},"bA":{"i":["1"],"d":["1"],"d.E":"1"},"ao":{"bg":["1","2"]},"q":{"i":["1"],"d":["1"]},"bR":{"t":[]},"a2":{"t":[]},"V":{"t":[]},"aM":{"t":[]},"bX":{"t":[]},"br":{"t":[]},"cj":{"t":[]},"ap":{"t":[]},"bT":{"t":[]},"cc":{"t":[]},"bq":{"t":[]},"cw":{"M":[]},"cX":{"q":["a"],"i":["a"],"d":["a"]},"ci":{"q":["a"],"i":["a"],"d":["a"]},"dh":{"q":["a"],"i":["a"],"d":["a"]},"cV":{"q":["a"],"i":["a"],"d":["a"]},"df":{"q":["a"],"i":["a"],"d":["a"]},"cW":{"q":["a"],"i":["a"],"d":["a"]},"dg":{"q":["a"],"i":["a"],"d":["a"]},"cK":{"q":["p"],"i":["p"],"d":["p"]},"cL":{"q":["p"],"i":["p"],"d":["p"]}}'))
A.i7(v.typeUniverse,JSON.parse('{"i":1,"cl":1,"b8":1,"c3":1,"aL":1,"ar":1,"bu":1,"bv":1,"bw":1,"bG":1,"cq":1,"cp":1,"cu":1,"by":1,"cv":1,"bU":2}'))
var u={o:"Cannot fire new event. Controller is already firing an event",c:"Error handler must accept one Object or one Object and a StackTrace as arguments, and return a value of the returned future's type",r:"[decodeFunction] decryption failed even after ratchting",u:"[ratchedKeyInternal] cannot ratchet anymore",h:"]: lastError != CryptorError.kOk, reset state to kNew",f:"decodeFunction: decryption success, buffer length ",D:"decodeFunction::decryptFrameInternal: decrypted: ",E:"decodeFunction::decryptFrameInternal: ratchetKey: decryption ok, newState: kKeyRatcheted"}
var t=(function rtii(){var s=A.aY
return{J:s("b4"),Y:s("er"),V:s("i<@>"),C:s("t"),B:s("cK"),q:s("cL"),Z:s("jw"),O:s("cV"),k:s("cW"),U:s("cX"),b:s("m"),d:s("d<@>"),s:s("y<a9>"),r:s("y<@>"),t:s("y<a>"),c:s("y<f?>"),u:s("ba"),m:s("j"),g:s("J"),E:s("K<@>"),e:s("v"),h:s("bc"),j:s("q<@>"),L:s("aI"),f:s("bg<@,@>"),a:s("aJ"),P:s("w"),K:s("f"),F:s("cd"),M:s("jA"),l:s("M"),N:s("a9"),R:s("n"),_:s("a2"),G:s("df"),w:s("dg"),x:s("dh"),p:s("ci"),o:s("aO"),aY:s("x<@>"),aQ:s("x<a>"),A:s("aS<f?,f?>"),W:s("bH<aH>"),y:s("ay"),i:s("p"),z:s("@"),v:s("@(f)"),Q:s("@(f,M)"),S:s("a"),bW:s("b6?"),bc:s("R<w>?"),b1:s("j?"),I:s("bc?"),X:s("f?"),T:s("a9?"),D:s("ci?"),cG:s("ay?"),dd:s("p?"),a3:s("a?"),ae:s("fO?"),n:s("fO"),H:s("~"),bo:s("~(f)"),aD:s("~(f,M)")}})();(function constants(){var s=hunkHelpers.makeConstList
B.N=J.m.prototype
B.A=J.y.prototype
B.f=J.b9.prototype
B.i=J.aF.prototype
B.O=J.J.prototype
B.P=J.v.prototype
B.r=A.bh.prototype
B.d=A.bm.prototype
B.C=J.ce.prototype
B.t=J.aO.prototype
B.m=new A.cD()
B.u=new A.cE()
B.v=function getTagFallback(o) {
  var s = Object.prototype.toString.call(o);
  return s.substring(8, s.length - 1);
}
B.F=function() {
  var toStringFunction = Object.prototype.toString;
  function getTag(o) {
    var s = toStringFunction.call(o);
    return s.substring(8, s.length - 1);
  }
  function getUnknownTag(object, tag) {
    if (/^HTML[A-Z].*Element$/.test(tag)) {
      var name = toStringFunction.call(object);
      if (name == "[object Object]") return null;
      return "HTMLElement";
    }
  }
  function getUnknownTagGenericBrowser(object, tag) {
    if (object instanceof HTMLElement) return "HTMLElement";
    return getUnknownTag(object, tag);
  }
  function prototypeForTag(tag) {
    if (typeof window == "undefined") return null;
    if (typeof window[tag] == "undefined") return null;
    var constructor = window[tag];
    if (typeof constructor != "function") return null;
    return constructor.prototype;
  }
  function discriminator(tag) { return null; }
  var isBrowser = typeof HTMLElement == "function";
  return {
    getTag: getTag,
    getUnknownTag: isBrowser ? getUnknownTagGenericBrowser : getUnknownTag,
    prototypeForTag: prototypeForTag,
    discriminator: discriminator };
}
B.K=function(getTagFallback) {
  return function(hooks) {
    if (typeof navigator != "object") return hooks;
    var userAgent = navigator.userAgent;
    if (typeof userAgent != "string") return hooks;
    if (userAgent.indexOf("DumpRenderTree") >= 0) return hooks;
    if (userAgent.indexOf("Chrome") >= 0) {
      function confirm(p) {
        return typeof window == "object" && window[p] && window[p].name == p;
      }
      if (confirm("Window") && confirm("HTMLElement")) return hooks;
    }
    hooks.getTag = getTagFallback;
  };
}
B.G=function(hooks) {
  if (typeof dartExperimentalFixupGetTag != "function") return hooks;
  hooks.getTag = dartExperimentalFixupGetTag(hooks.getTag);
}
B.J=function(hooks) {
  if (typeof navigator != "object") return hooks;
  var userAgent = navigator.userAgent;
  if (typeof userAgent != "string") return hooks;
  if (userAgent.indexOf("Firefox") == -1) return hooks;
  var getTag = hooks.getTag;
  var quickMap = {
    "BeforeUnloadEvent": "Event",
    "DataTransfer": "Clipboard",
    "GeoGeolocation": "Geolocation",
    "Location": "!Location",
    "WorkerMessageEvent": "MessageEvent",
    "XMLDocument": "!Document"};
  function getTagFirefox(o) {
    var tag = getTag(o);
    return quickMap[tag] || tag;
  }
  hooks.getTag = getTagFirefox;
}
B.I=function(hooks) {
  if (typeof navigator != "object") return hooks;
  var userAgent = navigator.userAgent;
  if (typeof userAgent != "string") return hooks;
  if (userAgent.indexOf("Trident/") == -1) return hooks;
  var getTag = hooks.getTag;
  var quickMap = {
    "BeforeUnloadEvent": "Event",
    "DataTransfer": "Clipboard",
    "HTMLDDElement": "HTMLElement",
    "HTMLDTElement": "HTMLElement",
    "HTMLPhraseElement": "HTMLElement",
    "Position": "Geoposition"
  };
  function getTagIE(o) {
    var tag = getTag(o);
    var newTag = quickMap[tag];
    if (newTag) return newTag;
    if (tag == "Object") {
      if (window.DataView && (o instanceof window.DataView)) return "DataView";
    }
    return tag;
  }
  function prototypeForTagIE(tag) {
    var constructor = window[tag];
    if (constructor == null) return null;
    return constructor.prototype;
  }
  hooks.getTag = getTagIE;
  hooks.prototypeForTag = prototypeForTagIE;
}
B.H=function(hooks) {
  var getTag = hooks.getTag;
  var prototypeForTag = hooks.prototypeForTag;
  function getTagFixed(o) {
    var tag = getTag(o);
    if (tag == "Document") {
      if (!!o.xmlVersion) return "!Document";
      return "!HTMLDocument";
    }
    return tag;
  }
  function prototypeForTagFixed(tag) {
    if (tag == "Document") return null;
    return prototypeForTag(tag);
  }
  hooks.getTag = getTagFixed;
  hooks.prototypeForTag = prototypeForTagFixed;
}
B.w=function(hooks) { return hooks; }

B.L=new A.cc()
B.a3=new A.d6()
B.k=new A.di()
B.n=new A.cw()
B.l=new A.W(0,"kNew")
B.h=new A.W(1,"kOk")
B.x=new A.W(2,"kDecryptError")
B.y=new A.W(3,"kEncryptError")
B.o=new A.W(5,"kMissingKey")
B.z=new A.W(6,"kKeyRatcheted")
B.q=new A.W(7,"kInternalError")
B.M=new A.W(8,"kDisposed")
B.p=new A.c1(0,"kPBKDF2")
B.Q=new A.c1(1,"kHKDF")
B.a=new A.a7("CONFIG",700)
B.b=new A.a7("FINER",400)
B.j=new A.a7("FINE",500)
B.e=new A.a7("INFO",800)
B.c=new A.a7("WARNING",900)
B.D=new A.ah(0,"kAesGcm")
B.E=new A.ah(1,"kAesCbc")
B.B=s([B.D,B.E],A.aY("y<ah>"))
B.R=A.T("b4")
B.S=A.T("er")
B.T=A.T("cK")
B.U=A.T("cL")
B.V=A.T("cV")
B.W=A.T("cW")
B.X=A.T("cX")
B.Y=A.T("j")
B.Z=A.T("f")
B.a_=A.T("df")
B.a0=A.T("dg")
B.a1=A.T("dh")
B.a2=A.T("ci")})();(function staticFields(){$.dE=null
$.ax=A.I([],A.aY("y<f>"))
$.f5=null
$.eV=null
$.eU=null
$.fM=null
$.fG=null
$.fQ=null
$.dT=null
$.e3=null
$.eJ=null
$.aV=null
$.bN=null
$.bO=null
$.eD=!1
$.o=B.k
$.aB=A.I([],A.aY("y<aj>"))
$.eN=A.I([],A.aY("y<aD>"))
$.a4=A.bf(t.N,A.aY("c2"))
$.f1=0
$.hs=A.bf(t.N,t.L)})();(function lazyInitializers(){var s=hunkHelpers.lazyFinal
s($,"jv","fU",()=>A.dY("_$dart_dartClosure"))
s($,"ju","el",()=>A.dY("_$dart_dartClosure_dartJSInterop"))
s($,"jP","cz",()=>A.f3(0))
s($,"jS","h8",()=>A.I([new J.bY()],A.aY("y<bp>")))
s($,"jC","fV",()=>A.a3(A.de({
toString:function(){return"$receiver$"}})))
s($,"jD","fW",()=>A.a3(A.de({$method$:null,
toString:function(){return"$receiver$"}})))
s($,"jE","fX",()=>A.a3(A.de(null)))
s($,"jF","fY",()=>A.a3(function(){var $argumentsExpr$="$arguments$"
try{null.$method$($argumentsExpr$)}catch(r){return r.message}}()))
s($,"jI","h0",()=>A.a3(A.de(void 0)))
s($,"jJ","h1",()=>A.a3(function(){var $argumentsExpr$="$arguments$"
try{(void 0).$method$($argumentsExpr$)}catch(r){return r.message}}()))
s($,"jH","h_",()=>A.a3(A.fd(null)))
s($,"jG","fZ",()=>A.a3(function(){try{null.$method$}catch(r){return r.message}}()))
s($,"jL","h3",()=>A.a3(A.fd(void 0)))
s($,"jK","h2",()=>A.a3(function(){try{(void 0).$method$}catch(r){return r.message}}()))
s($,"jM","eO",()=>A.hL())
s($,"jO","h5",()=>new Int8Array(A.ac(A.I([-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-2,-1,-2,-2,-2,-2,-2,62,-2,62,-2,63,52,53,54,55,56,57,58,59,60,61,-2,-2,-2,-1,-2,-2,-2,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,-2,-2,-2,-2,63,-2,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,-2,-2,-2,-2,-2],t.t))))
s($,"jN","h4",()=>A.f3(0))
s($,"jQ","h6",()=>A.eg(B.Z))
s($,"jR","h7",()=>Symbol("jsBoxedDartObjectProperty"))
s($,"jz","em",()=>{var r=new A.dD(A.hu(8))
r.bk()
return r})
s($,"jU","r",()=>A.d1("E2EE.Worker"))
s($,"jx","cy",()=>A.d1(""))})();(function nativeSupport(){!function(){var s=function(a){var m={}
m[a]=1
return Object.keys(hunkHelpers.convertToFastObject(m))[0]}
v.getIsolateTag=function(a){return s("___dart_"+a+v.isolateTag)}
var r="___dart_isolate_tags_"
var q=Object[r]||(Object[r]=Object.create(null))
var p="_ZxYxX"
for(var o=0;;o++){var n=s(p+"_"+o+"_")
if(!(n in q)){q[n]=1
v.isolateTag=n
break}}v.dispatchPropertyName=v.getIsolateTag("dispatch_record")}()
hunkHelpers.setOrUpdateInterceptorsByTag({SharedArrayBuffer:A.aK,ArrayBuffer:A.aJ,ArrayBufferView:A.bk,DataView:A.bh,Float32Array:A.c5,Float64Array:A.c6,Int16Array:A.c7,Int32Array:A.c8,Int8Array:A.c9,Uint16Array:A.ca,Uint32Array:A.cb,Uint8ClampedArray:A.bl,CanvasPixelArray:A.bl,Uint8Array:A.bm})
hunkHelpers.setOrUpdateLeafTags({SharedArrayBuffer:true,ArrayBuffer:true,ArrayBufferView:false,DataView:true,Float32Array:true,Float64Array:true,Int16Array:true,Int32Array:true,Int8Array:true,Uint16Array:true,Uint32Array:true,Uint8ClampedArray:true,CanvasPixelArray:true,Uint8Array:false})
A.aL.$nativeSuperclassTag="ArrayBufferView"
A.bB.$nativeSuperclassTag="ArrayBufferView"
A.bC.$nativeSuperclassTag="ArrayBufferView"
A.bi.$nativeSuperclassTag="ArrayBufferView"
A.bD.$nativeSuperclassTag="ArrayBufferView"
A.bE.$nativeSuperclassTag="ArrayBufferView"
A.bj.$nativeSuperclassTag="ArrayBufferView"})()
Function.prototype.$1=function(a){return this(a)}
Function.prototype.$0=function(){return this()}
Function.prototype.$2=function(a,b){return this(a,b)}
Function.prototype.$3=function(a,b,c){return this(a,b,c)}
Function.prototype.$4=function(a,b,c,d){return this(a,b,c,d)}
Function.prototype.$5=function(a,b,c,d,e){return this(a,b,c,d,e)}
Function.prototype.$6=function(a,b,c,d,e,f){return this(a,b,c,d,e,f)}
Function.prototype.$1$1=function(a){return this(a)}
convertAllToFastObject(w)
convertToFastObject($);(function(a){if(typeof document==="undefined"){a(null)
return}if(typeof document.currentScript!="undefined"){a(document.currentScript)
return}var s=document.scripts
function onLoad(b){for(var q=0;q<s.length;++q){s[q].removeEventListener("load",onLoad,false)}a(b.target)}for(var r=0;r<s.length;++r){s[r].addEventListener("load",onLoad,false)}})(function(a){v.currentScript=a
var s=A.jm
if(typeof dartMainRunner==="function"){dartMainRunner(s,[])}else{s([])}})})()
//# sourceMappingURL=e2ee.worker.dart.js.map

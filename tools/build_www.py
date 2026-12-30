#!/usr/bin/env python3
"""يبني www/index.html من التخيلية المعتمدة مرجعًا حرفيًا، مع طبقة تنفيذ حقيقية:
دخول بحساب يحدد الدور والشركة بلا منتقي شركة، إخفاء مبدلات التخيلية،
إطار هاتف كامل الشاشة، وطابور مزامنة محلي دائم للعمليات دون اتصال."""
import pathlib
src = pathlib.Path.home()/"workspace/ts-spaces/ayman-van-sales-lwjh-ltkhyly-lkml/index.html"
out = pathlib.Path.home()/"workspace/captain-app/www/index.html"
html = src.read_text(encoding="utf-8")

css = """
<style id="captain-real-app">
/* تنفيذ حقيقي: لا لوحة شاشات تخيلية ولا مبدل أدوار ولا لوحة منصة داخل الجوال */
.side,.view-switch,.role-switch,.laptop-col,.notch,.statusbar{display:none!important}
.stage{display:block;max-width:none;margin:0;padding:0}
.main-col,.phone-col{display:block;width:100%}
.phone{width:100%;max-width:none;height:100dvh;border:0;border-radius:0;box-shadow:none}
body{margin:0}
</style>
"""
html = html.replace("</head>", css + "</head>", 1)

js = r"""
<script id="captain-real-app-js">
/* ===== طبقة التنفيذ الحقيقي — الشريحة العمودية الأولى =====
   الحسابات التجريبية المزروعة في 0005_seed_demo_company.sql نفسها.
   الشركة والدور يعرفان من الحساب، لا منتقي شركة (قرار مالك 3).
   العمليات تحفظ محليًا أولًا في طابور دائم، والمزامنة ترسل لاحقًا
   إلى Supabase عند توفر الوصول؛ فشل الإرسال يبقي العملية في الطابور. */
var CAP_ACCOUNTS={
 '0933000111':{name:'أيمن',role:'manager',company:'شركة النور للتوزيع',pass:'12345678'},
 '0933000222':{name:'عمار',role:'supervisor',company:'شركة النور للتوزيع',pass:'12345678'},
 '0933000666':{name:'أحمد الحلبي',role:'rep',company:'شركة النور للتوزيع',pass:'12345678'}
};
var CAP_QUEUE_KEY='captain-sync-queue-v1';
function capQueue(){try{return JSON.parse(localStorage.getItem(CAP_QUEUE_KEY)||'[]')}catch(e){return[]}}
function capQueueSave(q){localStorage.setItem(CAP_QUEUE_KEY,JSON.stringify(q));state.syncQueue=q.length;}
function capEnqueue(type,payload){
  var q=capQueue();
  q.push({client_uuid:(crypto.randomUUID?crypto.randomUUID():'u'+Date.now()+Math.random()),
    type:type,payload:payload,created_at:new Date().toISOString(),
    company:COMPANY.name,role:state.viewRole,actor:ME});
  capQueueSave(q); return q.length;
}
function capPhoneValue(){return phoneValue('loginPhone');}
doLogin=function(){
  var phone=capPhoneValue();
  var p=document.getElementById('loginPass');
  var acc=CAP_ACCOUNTS[phone];
  if(!acc){toast('لا حساب بهذا الرقم في الشركة');return;}
  if(!p||p.value!==acc.pass){toast('كلمة المرور غير صحيحة');return;}
  state.viewRole=acc.role; ME=acc.name; COMPANY.name=acc.company;
  try{localStorage.setItem('captain-session',JSON.stringify({phone:phone,role:acc.role,name:acc.name}));}catch(e){}
  capQueueSave(capQueue());
  enterApp();
};
var capOrigEnter=enterApp;
enterApp=function(){state.stack=['home'];showScreen('home');toast('أهلًا بك، '+ME);};
/* تغليف عمليات الشريحة: حفظ محلي أولًا ثم تنفيذ الواجهة المعتمدة */
[['saveCustomer','customer.create'],['saveVisit','visit.record'],
 ['saveInvoice','invoice.create'],['saveCollect','receipt.create']].forEach(function(pair){
  var orig=window[pair[0]];
  if(typeof orig!=='function')return;
  window[pair[0]]=function(){
    var before=capQueue().length;
    var r=orig.apply(this,arguments);
    capEnqueue(pair[1],{screen:state.screen,customerId:state.customerId||state.visitCustomerId||null});
    if(capQueue().length>before)toast('حفظت على الجهاز — في طابور المزامنة ('+capQueue().length+')');
    return r;
  };
});
syncNow=function(){
  var q=capQueue();
  if(!q.length){toast('لا عمليات معلقة — كل شيء متزامن');return;}
  if(!navigator.onLine){toast('لا اتصال — تبقى '+q.length+' عملية في الطابور');return;}
  /* الإرسال الفعلي يتطلب وصول مشروع Captain؛ حتى يتوفر تبقى العمليات
     محفوظة ولا تحذف ولا تدعى متزامنة. */
  toast('الخادم غير متاح بعد — تبقى '+q.length+' عملية محفوظة في الطابور');
};
window.addEventListener('online',function(){if(capQueue().length)syncNow();});
capQueueSave(capQueue());
</script>
"""
html = html.replace("</body>", js + "</body>", 1)
out.write_text(html, encoding="utf-8")
print(out, len(html))

/* ===== Captain كابتن — طبقة الربط الحية =====
   الواجهة حرفيًا من التخيلية المعتمدة (تولّدها tools/build_www.py منها)،
   وهذه الطبقة تستبدل بيانات التخيلية التجريبية ببيانات Supabase الحية فقط:
   دخول حقيقي، عزل شركات RLS، طابور مزامنة دون اتصال، GPS حقيقي.
   لا حسابات جاهزة ولا أسماء ولا أرقام تجريبية في هذا الملف. */
var SB_URL='https://mglozesmrgaojflxbpvi.supabase.co';
var SB_KEY='sb_publishable_mL_TvVIuWBm0juB3ydXLYA_a_N9S4b7'; /* مفتاح عميل عام */
function lstore(k,v){if(v===undefined){try{return JSON.parse(localStorage.getItem(k))}catch(e){return null}}if(v===null)localStorage.removeItem(k);else localStorage.setItem(k,JSON.stringify(v));}
function luuid(){return crypto.randomUUID?crypto.randomUUID():'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g,function(c){var r=Math.random()*16|0;return(c=='x'?r:(r&0x3|0x8)).toString(16);});}
var session=lstore('captain-session');
var ctx=null; /* سياق الحساب من my_context: الشركة والدور والقسم */
var DB={};    /* صفوف حية خام بحسب الجدول */
var liveReady=false;
function saveSession(s){session=s;if(state.remember===false){try{sessionStorage.setItem('captain-session',JSON.stringify(s));}catch(e){}lstore('captain-session',null);}else lstore('captain-session',s);}
function clearSession(){session=null;ctx=null;liveReady=false;lstore('captain-session',null);try{sessionStorage.removeItem('captain-session');}catch(e){}}
if(!session){try{session=JSON.parse(sessionStorage.getItem('captain-session')||'null');}catch(e){session=null;}}
function sessionFromAuth(d){if(!d||!d.access_token)return null;return{access_token:d.access_token,refresh_token:d.refresh_token||null,expires_at:Date.now()+((d.expires_in||3600)*1000),user:d.user||null};}
function humanizeError(err){
  var raw=String((err&&err.message)||err||'');
  var low=raw.toLowerCase();
  if(low.indexOf('rate_limit_exceeded')>=0||low.indexOf('429')>=0)return'تم تجاوز عدد المحاولات المسموح — انتظر قليلاً ثم أعد المحاولة';
  if(low.indexOf('invalid login')>=0)return'رقم الجوال أو البريد أو كلمة المرور غير صحيحة';
  if(low.indexOf('email not confirmed')>=0)return'يرجى تأكيد بريدك الإلكتروني أولاً ثم تسجيل الدخول';
  if(low.indexOf('already registered')>=0||low.indexOf('user already')>=0)return'هذا البريد مسجّل مسبقاً — جرّب تسجيل الدخول';
  if(low.indexOf('failed to fetch')>=0||low.indexOf('networkerror')>=0)return'لا يوجد اتصال بالخادم — تحقق من الإنترنت';
  if(low.indexOf('42501')>=0||low.indexOf('forbidden')>=0||low.indexOf('permission')>=0)return'لا تملك صلاحية تنفيذ هذا الإجراء';
  if(low.indexOf('invalid_company_code')>=0)return'كود الشركة غير صحيح أو غير نشط أو منتهي الصلاحية';
  if(low.indexOf('join_code_required')>=0)return'أدخل كود الشركة (6 أحرف على الأقل)';
  if(low.indexOf('invalid_phone')>=0)return'رقم الجوال غير صحيح — يجب أن يبدأ بـ 09 ويتكون من 10 أرقام';
  if(low.indexOf('phone_required')>=0)return'رقم الجوال الصحيح مطلوب (يبدأ بـ 09 ويتكون من 10 أرقام)';
  if(low.indexOf('phone_already_used_in_company')>=0)return'رقم الجوال مستخدم مسبقاً لموظف آخر في هذه الشركة';
  if(low.indexOf('profile_already_exists')>=0)return'هذا المستخدم لديه حساب مفعّل مسبقاً';
  if(low.indexOf('request_not_pending')>=0)return'تمت معالجة هذا الطلب مسبقاً';
  if(low.indexOf('request_not_found')>=0)return'الطلب غير موجود';
  if(low.indexOf('manager_only')>=0)return'هذا الإجراء متاح للمدير العام فقط';
  if(low.indexOf('invalid_section')>=0)return'القسم المختار غير صالح';
  if(low.indexOf('invalid_role')>=0)return'الدور المختار غير صالح';
  if(low.indexOf('company_and_manager_name_required')>=0)return'أدخل اسم الشركة واسم المدير العام';
  if(low.indexOf('full_name_required')>=0)return'أدخل الاسم الكامل';
  if(low.indexOf('already_active')>=0)return'حسابك مفعّل مسبقاً في شركة';
  if(low.indexOf('phone_required')>=0)return'رقم جوال الموظف مفقود — أدخله في بطاقة الطلب ثم وافق';
  if(low.indexOf('phone_already_used')>=0)return'رقم الجوال مستخدم لحساب آخر في الشركة';
  if(low.indexOf('contact_role')>=0)return'تعذّر حفظ مسؤول المحل — اختر صفته ثم أعد المحاولة';
  if(low.indexOf('null value in column')>=0||low.indexOf('violates not-null')>=0)return'بيانات ناقصة — أكمل الحقول المطلوبة ثم أعد المحاولة';
  if(low.indexOf('duplicate key')>=0)return'هذا السجل موجود مسبقاً';
  if(low.indexOf('foreign key')>=0)return'مرجع مرتبط غير موجود — حدّث البيانات ثم أعد المحاولة';
  if(low.indexOf('row-level security')>=0)return'تعذّر إرسال العملية لأن سجلها الأساسي لم يصل الخادم بعد — أعد المحاولة وسيُرسَل الأساسي أولًا';
  if(low.indexOf('non-default')>=0||low.indexOf('generated')>=0)return'قيمة يحسبها الخادم بنفسه أُرسلت بالخطأ — أعد المحاولة بعد الإصلاح';
  if(low.indexOf('loading_order_incomplete')>=0)return'طلبية التحميل ناقصة: المندوب أو السيارة أو المستودع غير محدد — راجع المدير';
  return raw||'حدث خطأ غير متوقع — أعد المحاولة';
}
async function authFetch(path,body,method,token){
  var r=await fetch(SB_URL+'/auth/v1/'+path,{method:method||'POST',headers:{apikey:SB_KEY,'Content-Type':'application/json',Authorization:'Bearer '+(token||SB_KEY)},body:body?JSON.stringify(body):undefined});
  var d=await r.json().catch(function(){return{};});
  if(!r.ok)throw new Error(humanizeError(d.msg||d.message||d.error_description||d.error||('خطأ '+r.status)));
  return d;
}
async function refreshSession(){
  if(!session||!session.refresh_token)return false;
  try{var d=await authFetch('token?grant_type=refresh_token',{refresh_token:session.refresh_token});
    var s=sessionFromAuth(d);if(s){if(!s.user)s.user=session.user;saveSession(s);return true;}}catch(e){}
  return false;
}
async function api(path,opts){
  opts=opts||{};
  var doFetch=function(){return fetch(SB_URL+path,{method:opts.method||'GET',
    headers:Object.assign({apikey:SB_KEY,Authorization:'Bearer '+((session&&session.access_token)||SB_KEY),'Content-Type':'application/json'},opts.headers||{}),
    body:opts.body!==undefined?JSON.stringify(opts.body):undefined});};
  var r=await doFetch();
  if(r.status===401&&session&&await refreshSession())r=await doFetch();
  if(opts.raw)return r;
  var d=await r.json().catch(function(){return null;});
  if(!r.ok){var rawMsg=(d&&(d.message||d.msg||d.hint))||('خطأ '+r.status);var e=new Error(humanizeError(rawMsg));e.status=r.status;e.data=d;e.rawMessage=rawMsg;throw e;}
  return d;
}
function rest(table,query){return api('/rest/v1/'+table+(query?'?'+query:''));}
function rpc(name,args){return api('/rest/v1/rpc/'+name,{method:'POST',body:args||{}});}
/* ===== طابور المزامنة: دون اتصال أولًا، عملية فاشلة لا تُحذف ولا تُدّعى مزامنتها ===== */
function _syncQueueKey(base){var uid=(typeof session!=='undefined'&&session&&session.user&&session.user.id)||'anon';return base+'-'+uid;}
function syncQueueItems(){return lstore(_syncQueueKey('captain-queue-v3'))||[];}
function syncQueueSave(q){lstore(_syncQueueKey('captain-queue-v3'),q);state.syncQueue=syncTotalCount();}
function syncFailedItems(){return lstore(_syncQueueKey('captain-queue-failed'))||[];}
function syncFailedSave(arr){lstore(_syncQueueKey('captain-queue-failed'),arr);state.syncQueue=syncTotalCount();if(typeof updateFailedSyncBanner==='function')updateFailedSyncBanner();}
function syncTotalCount(){return syncQueueItems().length+syncFailedItems().length+trackQueueItems().length;}
var GENERATED_COLS=['cash_difference_amount','difference_quantity','geo_point'];
function stripGenerated(row){if(!row||typeof row!=='object')return row;GENERATED_COLS.forEach(function(c){delete row[c];});return row;}
function _stableKey(o){try{return JSON.stringify(o,Object.keys(o||{}).sort());}catch(e){return String(o);}}
function syncItemKey(it){
  if(!it||!it.payload)return it&&it.qid;
  var pl=it.payload;
  if(it.kind==='rpc')return 'rpc:'+pl.name+':'+_stableKey(pl.args||{});
  var row=pl.row||{};
  var id=row.id||row.client_uuid||pl.filter||'';
  return it.kind+':'+(pl.table||'')+':'+id+':'+(id?'':_stableKey(row));
}
function _depRank(it){
  var t=it&&it.payload&&it.payload.table;
  var first={tours:0,customers:0,distribution_plans:0,loading_orders:0,inventory_counts:0,customer_categories:0,items:0};
  if(it&&it.kind==='rpc'&&it.payload.name==='create_loading_order')return 0;
  return (t&&first[t]!==undefined)?first[t]:1;
}
function repairSyncItems(list){
  var out=[];var seen={};
  (list||[]).forEach(function(it){
    if(!it||!it.payload)return;
    if(it.payload.row)stripGenerated(it.payload.row);
    if(it.payload.table==='loading_orders'&&it.payload.row){
      var r=it.payload.row;
      if(!r.representative_id&&ctx)r.representative_id=ctx.profile_id;
      if(!r.vehicle_id){var v=(DB.vehicles||[]).filter(function(x){return x.representative_id===r.representative_id&&x.is_active!==false;})[0]||(DB.vehicles||[])[0];if(v)r.vehicle_id=v.id;}
      if(!r.warehouse_id){var w=(DB.warehouses||[]).filter(function(x){return x.is_main;})[0]||(DB.warehouses||[])[0];if(w)r.warehouse_id=w.id;}
    }
    var k=syncItemKey(it);
    if(seen[k])return;seen[k]=1;out.push(it);
  });
  /* دمج طلبية التحميل وبنودها القديمة في عملية خادمية ذرية واحدة */
  var orders={};out.forEach(function(it){if(it.payload.table==='loading_orders'&&it.payload.row&&it.payload.row.id)orders[it.payload.row.id]=it;});
  var merged=[];
  out.forEach(function(it){
    if(it.payload.table==='loading_order_items'&&orders[it.payload.row&&it.payload.row.loading_order_id]){
      var o=orders[it.payload.row.loading_order_id];
      o._items=o._items||[];o._items.push(it.payload.row);return;
    }
    merged.push(it);
  });
  merged.forEach(function(it){
    if(it.payload.table==='loading_orders'&&it._items&&it._items.length){
      it.kind='rpc';it.payload={name:'create_loading_order',args:{p_order:it.payload.row,p_items:it._items}};delete it._items;
    }
  });
  /* زيارة مرتبطة بجولة لم تصل: توليد عملية الجولة قبلها بدل فقد الربط */
  var tourIds={};merged.forEach(function(it){if(it.payload.table==='tours'&&it.payload.row)tourIds[it.payload.row.id]=1;});
  var extra=[];
  merged.forEach(function(it){
    var r=it.payload.row;
    if(it.payload.table==='visits'&&r&&r.tour_id&&!tourIds[r.tour_id]&&ctx){
      tourIds[r.tour_id]=1;
      extra.push({qid:luuid(),client_uuid:r.tour_id,kind:'insert',label:'بدء جولة',
        created_at:it.created_at||new Date().toISOString(),attempts:0,last_error:null,
        payload:{table:'tours',row:{id:r.tour_id,company_id:r.company_id||ctx.company_id,
          representative_id:r.representative_id||ctx.profile_id,status:'running',
          started_at:it.created_at||new Date().toISOString(),client_uuid:r.tour_id}}});
    }
  });
  return extra.concat(merged).sort(function(a,b){return _depRank(a)-_depRank(b);});
}
function backupSyncQueues(){
  var key=_syncQueueKey('captain-queue-backup');
  if(!lstore(key))lstore(key,{at:new Date().toISOString(),queue:syncQueueItems(),failed:syncFailedItems()});
}
function updateFailedSyncBanner(){
  var dead=syncFailedItems();
  var el=document.getElementById('capFailedSyncBanner');
  if(!dead.length){if(el)el.remove();return;}
  if(!el){
    el=document.createElement('div');
    el.id='capFailedSyncBanner';
    el.setAttribute('dir','rtl');
    el.style.cssText='position:fixed;top:0;inset-inline:0;z-index:9999;background:#b91c1c;color:#fff;padding:10px 14px;display:flex;align-items:center;justify-content:space-between;gap:10px;font-size:13px;font-weight:700;box-shadow:0 4px 12px rgba(0,0,0,.22)';
    document.body.appendChild(el);
  }
  el.innerHTML='<span>⚠ يوجد <bdi class="mono">'+fmt(dead.length)+'</bdi> عملية لم تُرسَل للخادم بعد</span>'
    +'<button type="button" onclick="openFailedSyncSheet()" style="background:#fff;color:#b91c1c;border:0;border-radius:10px;padding:9px 14px;font-weight:800;font-size:12px;min-height:44px;cursor:pointer">عرض وإعادة المحاولة</button>';
}
function _failedItemKey(it,i){
  if(it&&(it.id||it.client_uuid||it._qid))return String(it.id||it.client_uuid||it._qid);
  return 'idx:'+i;
}
function _findFailedIdxByKey(dead,key){
  for(var i=0;i<dead.length;i++){if(_failedItemKey(dead[i],i)===String(key))return i;}
  return -1;
}
function openFailedSyncSheet(){
  var dead=syncFailedItems();
  if(!dead.length){updateFailedSyncBanner();toast('لا توجد عمليات فاشلة');return;}
  var rows=dead.map(function(it,i){
    var k=_failedItemKey(it,i).replace(/'/g,'');
    return '<div class="card" style="margin-bottom:8px;padding:10px">'
      +'<div class="b700">'+esc(it.label||it.kind||'عملية')+'</div>'
      +'<div class="muted fs12 mt4">'+esc(humanizeError(it.last_error||'فشلت المزامنة'))+'</div>'
      +'<div class="btn-row mt8">'
      +'<button class="btn primary sm" onclick="retryFailedSyncItem(\''+k+'\')">إعادة المحاولة</button>'
      +'<button class="btn danger sm" onclick="confirmDropFailedSyncItem(\''+k+'\')">حذف</button>'
      +'</div></div>';
  }).join('');
  openSheet('عمليات تحتاج مراجعة','لم تُرسَل هذه العمليات للخادم بعد — يمكنك إعادة المحاولة بضغطة واحدة',rows+'<div class="sp8"></div><button class="btn amber full" onclick="retryAllFailedSyncItems()">إعادة محاولة الكل</button>');
}
function retryFailedSyncItem(key){
  backupSyncQueues();
  var dead=syncFailedItems();var idx=_findFailedIdxByKey(dead,key);if(idx<0)return;
  var it=dead[idx];
  dead.splice(idx,1);syncFailedSave(dead);
  it.attempts=0;it.last_error=null;
  var q=repairSyncItems(syncQueueItems().concat([it]));syncQueueSave(q);
  closeSheet();syncQueueNow(true);
}
function retryAllFailedSyncItems(){
  var dead=syncFailedItems();if(!dead.length)return;
  backupSyncQueues();
  dead.forEach(function(it){it.attempts=0;it.last_error=null;});
  var q=repairSyncItems(syncQueueItems().concat(dead));
  syncQueueSave(q);syncFailedSave([]);
  closeSheet();syncQueueNow(true);
}
function confirmDropFailedSyncItem(key){
  var dead=syncFailedItems();var idx=_findFailedIdxByKey(dead,key);if(idx<0)return;
  var it=dead[idx];
  var lbl=esc(it.label||it.kind||'هذه العملية');
  var safeKey=String(key).replace(/'/g,'');
  openSheet('تأكيد حذف العملية الفاشلة','لا يمكن التراجع عن الحذف بعد التأكيد',
    '<div dir="rtl" class="card" style="margin-bottom:10px">'
    +'<div class="b700">'+lbl+'</div>'
    +'<div class="muted fs12 mt4">هل أنت متأكد من حذف هذه العملية نهائياً دون إرسالها للخادم؟</div>'
    +'</div>'
    +'<div class="btn-row">'
    +'<button class="btn ghost" onclick="openFailedSyncSheet()">إلغاء</button>'
    +'<button class="btn danger" onclick="dropFailedSyncItem(\''+safeKey+'\')">تأكيد الحذف</button>'
    +'</div>');
}
function dropFailedSyncItem(key){
  var dead=syncFailedItems();var idx=_findFailedIdxByKey(dead,key);
  if(idx>=0){dead.splice(idx,1);syncFailedSave(dead);}
  if(dead.length)openFailedSyncSheet();else closeSheet();
}
setTimeout(function(){try{updateFailedSyncBanner();}catch(e){}},400);
function trackQueueItems(){return lstore('captain-track-queue')||[];}
function buildSyncItems(){
  var items=syncQueueItems().map(function(q,i){
    return {id:i+1,type:q.label||q.kind,title:q.label||q.kind,when:timeLabel(q.created_at),
      reason:q.last_error?humanizeError(q.last_error):(navigator.onLine?'جارٍ الإرسال الآن':'بانتظار عودة الشبكة'),tries:q.attempts||0};
  });
  syncFailedItems().forEach(function(q){
    items.push({id:items.length+1,type:q.label||q.kind,title:q.label||q.kind,when:timeLabel(q.created_at),
      reason:q.last_error?humanizeError(q.last_error):'بانتظار إعادة المحاولة',tries:q.attempts||0});
  });
  var tq=trackQueueItems();
  if(tq.length)items.push({id:items.length+1,type:'نقاط تتبع',title:fmt(tq.length)+' نقطة تتبع',when:timeLabel(tq[0].recorded_at),
    reason:trackState.lastError?humanizeError(trackState.lastError):(navigator.onLine?'جارٍ إرسالها الآن':'بانتظار عودة الشبكة'),tries:trackFailCount||0});
  return items;
}
function trackQueueSave(arr){lstore('captain-track-queue',arr);state.syncQueue=syncTotalCount();}
function isUserEditingInput(){
  var ae=document.activeElement;
  if(!ae)return false;
  var tag=(ae.tagName||'').toUpperCase();
  return tag==='INPUT'||tag==='TEXTAREA'||tag==='SELECT';
}
function enqueue(kind,payload,label){
  if(payload&&payload.row)stripGenerated(payload.row);
  var item={qid:luuid(),client_uuid:payload.client_uuid||(payload.row&&payload.row.client_uuid)||luuid(),kind:kind,payload:payload,label:label||kind,created_at:new Date().toISOString(),attempts:0,last_error:null};
  var key=syncItemKey(item);
  var existing=syncQueueItems().concat(syncFailedItems()).filter(function(x){return syncItemKey(x)===key;})[0];
  if(existing)return existing;
  var q=syncQueueItems();q.push(item);syncQueueSave(q);return item;
}
function isIdempotentConflict(item,err){
  if(!err||err.status!==409)return false;
  if(item.kind==='rpc')return false;
  var msg=String((err.data&&(err.data.message||err.data.details))||err.message||'').toLowerCase();
  return msg.indexOf('client_uuid')>=0||msg.indexOf('duplicate key')>=0&&item.payload&&item.payload.row&&item.payload.row.client_uuid;
}
var trackFlushing=false;
var trackFailCount=0;
async function flushTrackingPoints(){
  if(trackFlushing||!session||!navigator.onLine)return 0;
  var tq=trackQueueItems();
  if(!tq.length)return 0;
  trackFlushing=true;
  var sent=0;
  try{
    var batch=tq.slice(0,25);
    await api('/rest/v1/tracking_points',{method:'POST',headers:{Prefer:'return=minimal,resolution=ignore-duplicates'},body:batch});
    sent=batch.length;
    trackFailCount=0;
    trackQueueSave(tq.slice(batch.length));
  }catch(e){
    if(e.status===409){trackFailCount=0;trackQueueSave(tq.slice(25));}
    else if(e.status>=400&&e.status<500&&e.status!==401&&e.status!==429){
      trackFailCount++;
      trackState.lastError='خطأ إرسال التتبع ('+trackFailCount+'): '+e.message;
      toast('تعذّر إرسال دفعة نقاط التتبع: '+e.message);
      refreshTrackingStatus();
    }else{
      trackFailCount++;
      if(trackFailCount>=3){
        trackState.lastError='تأخر إرسال '+fmt(tq.length)+' نقطة تتبع — سيتم إعادة المحاولة';
        refreshTrackingStatus();
      }
    }
  }finally{trackFlushing=false;}
  return sent;
}
var syncing=false;var _failedAutoRepaired=false;
async function syncQueueNow(manual){
  if(syncing)return;
  if(!session){if(manual)toast('سجّل الدخول أولًا للمزامنة');return;}
  if(!navigator.onLine){state.offline=true;if(manual)toast('لا اتصال الآن — العمليات محفوظة في الطابور على الجهاز');return;}
  syncing=true;var done=0,failed=0,movedDead=0;
  try{
    await flushTrackingPoints();
    if(!_failedAutoRepaired&&syncFailedItems().length){
      _failedAutoRepaired=true;backupSyncQueues();
      var dead=syncFailedItems();dead.forEach(function(it){it.attempts=0;it.last_error=null;});
      syncQueueSave(repairSyncItems(syncQueueItems().concat(dead)));syncFailedSave([]);
    }
    var q=repairSyncItems(syncQueueItems());syncQueueSave(q);
    q.forEach(function(x){if(!x.qid)x.qid=luuid();});syncQueueSave(q);
    var i=0;
    var drop=function(id){q=syncQueueItems().filter(function(x){return x.qid!==id;});syncQueueSave(q);};
    while(i<q.length){
      var item=q[i];
      try{
        if(item.payload.row)stripGenerated(item.payload.row);
        if(item.kind==='insert')await api('/rest/v1/'+item.payload.table,{method:'POST',headers:{Prefer:'return=minimal'},body:item.payload.row});
        else if(item.kind==='upsert')await api('/rest/v1/'+item.payload.table+'?on_conflict='+item.payload.onConflict,{method:'POST',headers:{Prefer:'return=minimal,resolution=merge-duplicates'},body:item.payload.row});
        else if(item.kind==='delete')await api('/rest/v1/'+item.payload.table+'?'+item.payload.filter,{method:'DELETE',headers:{Prefer:'return=minimal'}});
        else if(item.kind==='patch')await api('/rest/v1/'+item.payload.table+'?'+item.payload.filter,{method:'PATCH',headers:{Prefer:'return=minimal'},body:item.payload.row});
        else if(item.kind==='rpc'){
          var res=await rpc(item.payload.name,item.payload.args);
          if(item.payload.onResult==='invoiceNumber'&&res&&res.invoice_number)state.lastInvoiceNumber=res.invoice_number;
          if(item.payload.onResult==='receiptNumber'&&res&&res.receipt_number)state.lastReceiptNumber=res.receipt_number;
        }
        drop(item.qid);done++;
      }catch(e){
        if(isIdempotentConflict(item,e)){drop(item.qid);done++;continue;}
        if(item.payload.table==='visits'&&item.payload.row&&item.payload.row.tour_id&&/مرجع|foreign key/i.test(e.message)&&!item._tourSynth){
          item._tourSynth=1;
          var rest=syncQueueItems().filter(function(x){return x.qid!==item.qid;});
          q=repairSyncItems([item].concat(rest));syncQueueSave(q);i=0;continue;
        }
        item.attempts=(item.attempts||0)+1;item.last_error=e.message;
        var fatal=(e.status>=400&&e.status<500&&e.status!==401&&e.status!==408&&e.status!==429);
        if(fatal){
          var dead=syncFailedItems();dead.unshift(item);syncFailedSave(dead);
          drop(item.qid);movedDead++;
        }else{
          q=syncQueueItems().map(function(x){return x.qid===item.qid?item:x;});syncQueueSave(q);failed++;break;
        }
      }
    }
  }finally{syncing=false;}
  state.offline=!navigator.onLine;
  if(done){state.lastSync='اليوم '+new Date().toTimeString().slice(0,5);lstore('captain-last-sync',state.lastSync);}
  if(movedDead&&!manual)toast('رفض الخادم '+fmt(movedDead)+' عملية — راجع سجل الأخطاء');
  if(manual){
    if(movedDead)toast('تُركت '+fmt(movedDead)+' عملية فاشلة في سجل الأخطاء واستُمِرّ بالباقي');
    else toast(failed?('تعذّرت مزامنة عملية: '+((syncQueueItems()[0]||{}).last_error||'')):(done?('تمت مزامنة '+fmt(done)+' عملية'):'طابور المزامنة فارغ'));
  }
  /* لا نعيد تحميل القاعدة كاملة بسبب نقاط التتبع فقط، ولا نقطع الكتابة في النماذج */
  if((done||movedDead)&&ctx&&liveReady&&!isUserEditingInput()){
    loadAll(false).then(function(){if(!isUserEditingInput()&&state.screen!=='tour'&&state.screen!=='map')renderScreen(state.screen);}).catch(function(){});
  }
  return {done:done,failed:failed,dead:movedDead};
}
window.addEventListener('online',function(){state.offline=false;toast('عاد الاتصال — جارٍ مزامنة الطابور');syncQueueNow(false);});
setInterval(function(){if(session&&navigator.onLine&&(trackQueueItems().length||syncQueueItems().length||syncFailedItems().length))syncQueueNow(false);},30000);
window.addEventListener('offline',function(){state.offline=true;toast('انقطع الاتصال — الحفظ محلي في طابور المزامنة');});
/* queueSync في التخيلية كانت عدّادًا تجريبيًا؛ الآن الطابور الحقيقي وحده */
queueSync=function(){state.syncQueue=syncTotalCount();};
syncNow=function(){syncQueueNow(true);};
toggleOffline=function(){state.offline=!navigator.onLine;toast(state.offline?'لا اتصال الآن — كل حفظ يذهب لطابور المزامنة':'متصل — جارٍ مزامنة الطابور');if(!state.offline)syncQueueNow(false);renderScreen(state.screen);};
/* ===== GPS حقيقي: Capacitor Geolocation على الأندرويد، ومتصفح الويب بديلًا ===== */
var realGPS=null; /* {lat,lng,acc,at} */
var gpsWatchId=null;
function capGeo(){try{return window.Capacitor&&Capacitor.Plugins&&Capacitor.Plugins.Geolocation;}catch(e){return null;}}
async function getGPSOnce(){
  var g=capGeo();
  if(g){
    try{
      var perm=await g.checkPermissions();
      if(perm.location!=='granted'&&perm.coarseLocation!=='granted')perm=await g.requestPermissions();
      var pos=await g.getCurrentPosition({enableHighAccuracy:true,timeout:20000,maximumAge:5000});
      realGPS={lat:pos.coords.latitude,lng:pos.coords.longitude,acc:pos.coords.accuracy,at:Date.now()};
      return realGPS;
    }catch(e){throw new Error('تعذّر تحديد الموقع: '+(e.message||e));}
  }
  return new Promise(function(resolve,reject){
    if(!navigator.geolocation){reject(new Error('تحديد الموقع غير متاح على هذا الجهاز'));return;}
    navigator.geolocation.getCurrentPosition(function(pos){
      realGPS={lat:pos.coords.latitude,lng:pos.coords.longitude,acc:pos.coords.accuracy,at:Date.now()};
      resolve(realGPS);
    },function(err){reject(new Error('تعذّر تحديد الموقع: '+err.message));},{enableHighAccuracy:true,timeout:20000,maximumAge:5000});
  });
}
/* ===== محرك التتبع: خدمة أمامية بإشعار + نبض احتياطي + تحديث حي للنقطة =====
   العطل المشخّص من لقطات المالك والقاعدة: نقطتان فقط ثم توقف، لأن المراقبة
   كانت في واجهة التطبيق وحده بلا خدمة أمامية، ونقطة الخريطة تُرسم مرة
   واحدة ولا تتحرك مع الموقع، والجولة لا تُستكمل بعد إغلاق التطبيق. */
var trackState={points:0,lastAt:0,lastSent:null,lastError:null,bgId:null,watchdog:null,starting:false};
function capBgGeo(){try{return window.Capacitor&&Capacitor.Plugins&&Capacitor.Plugins.BackgroundGeolocation;}catch(e){return null;}}
function updateGpsMarkers(p){
  var reg=window.__capGps||{};
  Object.keys(reg).forEach(function(k){
    var e=reg[k];if(!e||!e.marker)return;
    try{
      e.marker.setLatLng([p.lat,p.lng]);
      if(e.circle){e.circle.setLatLng([p.lat,p.lng]);if(p.acc)e.circle.setRadius(Math.max(15,p.acc));}
      var el=e.marker.getElement&&e.marker.getElement();
      var chip=el&&el.querySelector('.gps-chip');
      if(chip)chip.innerHTML='دقة GPS: <span class="ltr">'+Math.round(p.acc||0)+'</span> م';
    }catch(err){}
  });
}
function trackingStatusText(){
  if(!state.tourOn)return 'التتبع متوقف — لا جولة جارية';
  if(state.tourPaused)return 'التتبع متوقف مؤقتًا — نقاط مسجلة: '+fmt(trackState.points);
  if(trackState.lastError)return 'التتبع متعثر: '+trackState.lastError;
  if(!trackState.lastAt)return 'التتبع يبدأ — جارٍ التقاط أول نقطة موقع…';
  var t=new Date(trackState.lastAt).toTimeString().slice(0,8);
  return 'التتبع يعمل — نقاط مسجلة: '+fmt(trackState.points)+' — آخر نقطة '+t+(realGPS&&realGPS.acc?' — دقة '+fmt(Math.round(realGPS.acc))+' م':'');
}
function refreshTrackingStatus(){
  ['tourBody','mapBody'].forEach(function(id){
    var body=document.getElementById(id);if(!body)return;
    var el=body.querySelector('#capTrackStatus');
    if(!state.tourOn){if(el)el.remove();return;}
    if(!el){
      el=document.createElement('div');el.id='capTrackStatus';
      el.setAttribute('role','status');
      el.style.cssText='margin:0 0 8px;padding:8px 12px;border-radius:12px;background:var(--cap-amber-soft,#FFF3D6);color:var(--cap-text,#0B3B4D);font-size:13px;font-weight:700;text-align:center';
      body.insertBefore(el,body.firstChild);
    }
    el.textContent=trackingStatusText();
  });
  var idle=document.querySelector('#powerIdle .pi-sub');
  if(idle&&state.tourOn)idle.textContent=trackingStatusText();
}
function onTrackPoint(p){
  realGPS=p;updateGpsMarkers(p);
  if(!state.tourOn||state.tourPaused||!state.tourUuid||!ctx)return;
  var now=Date.now();
  var last=trackState.lastSent;
  var moved=last?haversineM(p.lat,p.lng,last.lat,last.lng):1e9;
  /* خنق مهذب: نقطة كل 10 ثوانٍ عند حركة 8م، أو نبضة كل 30 ثانية ولو واقفًا */
  if(last&&now-last.at<10000)return;
  if(last&&moved<8&&now-last.at<30000)return;
  trackState.lastSent={lat:p.lat,lng:p.lng,at:now};
  trackState.points++;trackState.lastAt=now;trackState.lastError=null;
  var tq=trackQueueItems();
  tq.push({company_id:ctx.company_id,tour_id:state.tourUuid,
    representative_id:ctx.profile_id,lat:p.lat,lng:p.lng,accuracy_m:p.acc?Math.round(p.acc):null,
    recorded_at:new Date(now).toISOString(),client_uuid:luuid()});
  trackQueueSave(tq);
  var saved=lstore('captain-tour');if(saved){saved.points=trackState.points;saved.lastAt=trackState.lastAt;lstore('captain-tour',saved);}
  flushTrackingPoints();
  refreshTrackingStatus();
  checkPlanBoundaryAlert(p);
}
/* ===== تنبيه عائم صغير عند مغادرة المندوب لحدود أحياء خطته ===== */
var planExitAlert={outside:false,lastToastAt:0};
function hidePlanExitBanner(){
  var el=document.getElementById('capPlanExitBanner');
  if(el)el.remove();
}
function showPlanExitBanner(msg){
  var el=document.getElementById('capPlanExitBanner');
  if(!el){
    el=document.createElement('div');el.id='capPlanExitBanner';
    el.setAttribute('role','alert');el.dir='rtl';
    el.style.cssText='position:fixed;top:12px;inset-inline:12px;z-index:2500;padding:10px 14px;border-radius:12px;background:#C0392B;color:#fff;font-weight:700;font-size:13px;text-align:center;box-shadow:0 6px 20px rgba(0,0,0,.28);display:flex;align-items:center;justify-content:center;gap:10px';
    document.body.appendChild(el);
  }
  el.innerHTML='<span>'+esc(msg)+'</span><button type="button" onclick="this.parentNode.remove()" style="background:rgba(255,255,255,.22);color:#fff;border:0;border-radius:8px;padding:2px 8px;font-weight:900">✕</button>';
}
function checkPlanBoundaryAlert(p){
  if(!state.tourOn||state.tourPaused){hidePlanExitBanner();planExitAlert.outside=false;return;}
  var plan=typeof myPlanToday==='function'?myPlanToday():null;
  var allowed=(plan&&plan.districts&&plan.districts.length)?plan.districts:(state.tourDistrict?[state.tourDistrict]:[]);
  if(!allowed.length){hidePlanExitBanner();return;}
  var hasAnyRing=false,inside=false;
  for(var i=0;i<allowed.length;i++){
    var g=DISTRICT_GEO[allowed[i]];
    if(g&&g.r&&g.r.length>2){
      hasAnyRing=true;
      if(pointInRing([p.lat,p.lng],g.r)){inside=true;break;}
    }
  }
  if(!hasAnyRing){hidePlanExitBanner();return;}
  if(inside){
    if(planExitAlert.outside){toast('عدت إلى داخل حدود أحياء خطتك');}
    planExitAlert.outside=false;
    hidePlanExitBanner();
  }else{
    var label=allowed.length===1?districtLabel(allowed[0]):'أحياء خطتك';
    showPlanExitBanner('تنبيه: خرجت من حدود '+label);
    if(!planExitAlert.outside||Date.now()-planExitAlert.lastToastAt>120000){
      planExitAlert.outside=true;
      planExitAlert.lastToastAt=Date.now();
      toast('تنبيه: أنت خارج حدود '+label);
    }
  }
}
async function startGPSWatch(onPoint){
  stopGPSWatch();
  var cb=onPoint||onTrackPoint;
  var bg=capBgGeo();
  if(bg){
    try{
      trackState.bgId=await bg.addWatcher({
        backgroundTitle:'Captain كابتن — التتبع يعمل',
        backgroundMessage:'جولة التوزيع جارية ويُسجَّل موقعك لتغطية الأحياء',
        requestPermissions:true,stale:false,distanceFilter:5
      },function(loc,err){
        if(err){
          trackState.lastError=(err.code==='NOT_AUTHORIZED')
            ?'إذن الموقع مرفوض — فعّله من إعدادات التطبيق'
            :('تعذّر الموقع: '+(err.message||err.code||err));
          refreshTrackingStatus();return;
        }
        if(!loc)return;
        cb({lat:loc.latitude,lng:loc.longitude,acc:loc.accuracy,at:loc.time||Date.now()});
      });
      startTrackWatchdog(cb);
      return true;
    }catch(e){trackState.lastError='تعذّر بدء خدمة التتبع: '+(e.message||e);refreshTrackingStatus();}
  }
  var g=capGeo();
  if(g){
    try{
      var perm=await g.checkPermissions();
      if(perm.location!=='granted'&&perm.coarseLocation!=='granted')perm=await g.requestPermissions();
      if(perm.location!=='granted'&&perm.coarseLocation!=='granted'){
        trackState.lastError='إذن الموقع مرفوض — فعّله من إعدادات التطبيق';refreshTrackingStatus();return false;
      }
      gpsWatchId=await g.watchPosition({enableHighAccuracy:true,timeout:30000},function(pos,err){
        if(err||!pos)return;
        cb({lat:pos.coords.latitude,lng:pos.coords.longitude,acc:pos.coords.accuracy,at:Date.now()});
      });
      startTrackWatchdog(cb);
      return true;
    }catch(e){trackState.lastError='تعذّر بدء التتبع: '+(e.message||e);refreshTrackingStatus();return false;}
  }
  if(navigator.geolocation){
    gpsWatchId=navigator.geolocation.watchPosition(function(pos){
      cb({lat:pos.coords.latitude,lng:pos.coords.longitude,acc:pos.coords.accuracy,at:Date.now()});
    },function(err){trackState.lastError='تعذّر الموقع: '+err.message;refreshTrackingStatus();},
    {enableHighAccuracy:true,maximumAge:5000,timeout:30000});
    startTrackWatchdog(cb);
    return true;
  }
  trackState.lastError='تحديد الموقع غير متاح على هذا الجهاز';refreshTrackingStatus();
  return false;
}
/* نبض احتياطي: إن صمتت المراقبة 45 ثانية أثناء جولة، التقط نقطة مباشرة */
function startTrackWatchdog(cb){
  clearInterval(trackState.watchdog);
  trackState.watchdog=setInterval(function(){
    if(!state.tourOn||state.tourPaused)return;
    if(Date.now()-(trackState.lastAt||0)<45000)return;
    getGPSOnce().then(function(p){cb(p);}).catch(function(e){
      trackState.lastError=e.message;refreshTrackingStatus();
    });
  },15000);
}
function stopGPSWatch(){
  clearInterval(trackState.watchdog);trackState.watchdog=null;
  var bg=capBgGeo();
  if(trackState.bgId!==null&&trackState.bgId!==undefined){
    if(bg)bg.removeWatcher({id:trackState.bgId}).catch(function(){});
    trackState.bgId=null;
  }
  var g=capGeo();
  if(gpsWatchId!==null&&gpsWatchId!==undefined){
    if(g&&typeof gpsWatchId==='string')g.clearWatch({id:gpsWatchId}).catch(function(){});
    else if(navigator.geolocation)navigator.geolocation.clearWatch(gpsWatchId);
  }
  gpsWatchId=null;
}
/* استكمال جولة جارية بعد إغلاق التطبيق وإعادة فتحه */
function resumeTourIfAny(){
  var saved=lstore('captain-tour');
  if(!saved||!saved.uuid||!ctx)return false;
  state.tourUuid=saved.uuid;state.tourDistrict=saved.district||state.district;
  state.tourOn=true;state.tourPaused=false;
  state.tourQueue=districtCustomers(state.tourDistrict).map(function(c){return c.id;});
  trackState.points=saved.points||0;trackState.lastAt=saved.lastAt||0;
  startGPSWatch(onTrackPoint);
  refreshTrackingStatus();
  toast('استُكملت جولتك الجارية — التتبع يعمل');
  return true;
}
document.addEventListener('visibilitychange',function(){
  if(document.visibilityState!=='visible')return;
  if(state.tourOn&&!state.tourPaused){
    if(trackState.bgId===null&&gpsWatchId===null)startGPSWatch(onTrackPoint);
    getGPSOnce().then(onTrackPoint).catch(function(){});
    refreshTrackingStatus();
  }
});
locateMe=function(){
  state.mapTab='map';renderMap();
  getGPSOnce().then(function(p){
    toast('موقعك الحالي — دقة GPS: '+fmt(Math.round(p.acc))+' م');
    renderMap();
  }).catch(function(e){toast(e.message);});
};
function distanceToRingEdgeM(lat,lng,ring){
  var best=1e18;
  for(var i=0;i<ring.length-1;i++){
    var a=ring[i],b=ring[i+1];
    var dx=b[1]-a[1],dy=b[0]-a[0],l2=dx*dx+dy*dy;
    var t=l2?Math.max(0,Math.min(1,((lng-a[1])*dx+(lat-a[0])*dy)/l2)):0;
    var d=haversineM(lat,lng,a[0]+t*dy,a[1]+t*dx);
    if(d<best)best=d;
  }
  return best;
}
function nearbyBorderDistrict(lat,lng,insideDist,maxM){
  maxM=maxM||30;
  var best=null,bestD=maxM+0.1;
  Object.keys(DISTRICT_GEO).forEach(function(name){
    if(name===insideDist)return;
    var g=DISTRICT_GEO[name];if(!g||!g.r||g.r.length<3)return;
    var d=distanceToRingEdgeM(lat,lng,g.r);
    if(d<=maxM&&d<bestD){bestD=d;best={name:name,distance:Math.round(d)};}
  });
  return best;
}
function applyPickedDistrict(prefix,dist,p,info,adjustBorder){
  var secEl=document.getElementById(prefix+'Section');
  var sec=sectionOfDistrict(dist);
  if(secEl&&sec){secEl.value=sec.id;formSectionChanged(prefix);}
  var distEl=document.getElementById(prefix+'District');
  if(distEl)distEl.value=dist;
  if(info)info.innerHTML='الإحداثيات: <span class="ltr">'+p.lat.toFixed(5)+', '+p.lng.toFixed(5)+'</span> — دقة '+fmt(Math.round(p.acc))+' م — '+districtLabel(dist);
  if(adjustBorder){
    var nbUuid=nbUuidByName(dist);
    if(nbUuid&&navigator.onLine){
      rpc('adjust_border_for_customer',{p_target_nb:nbUuid,p_lat:p.lat,p_lng:p.lng,p_max_shift_m:20,p_pad_m:10})
        .then(function(res){
          if(res&&res.adjusted)toast('ثُبّت الزبون في '+districtLabel(dist)+' وعُدّل الحد ('+fmt(res.distance_m)+' م)');
          else if(res&&res.queued_request)toast('ثُبّت الزبون في '+districtLabel(dist)+' وأُرسل طلب تعديل الحد للمدير');
          else toast('ثُبّت الزبون في '+districtLabel(dist));
        }).catch(function(){toast('ثُبّت الزبون في '+districtLabel(dist));});
      return;
    }
  }
  toast('التُقط موقعك الحالي بدقة '+fmt(Math.round(p.acc))+' م وصُنّف ضمن '+districtLabel(dist));
}
useMyLocation=function(prefix){
  prefix=prefix||'add';
  var info=document.getElementById(prefix+'GpsInfo');
  if(info)info.textContent='جارٍ التقاط موقعك الحالي…';
  getGPSOnce().then(function(p){
    state.addPos={lat:p.lat,lon:p.lng,acc:p.acc};
    var dist=districtAtPoint(p.lat,p.lng);
    var near=dist?nearbyBorderDistrict(p.lat,p.lng,dist,30):null;
    if(dist&&near){
      var planDist=(state.tourOn&&state.tourDistrict)?state.tourDistrict:null;
      var suggested=(planDist===near.name)?near.name:dist;
      window._borderPick={prefix:prefix,p:p,info:info,d1:dist,d2:near.name};
      openSheet('الموقع على الحد بين حيين','اختر الحي الصحيح لتثبيت الزبون',
        '<div class="card" dir="rtl"><p class="para">موقعك الحالي داخل <b>'+esc(districtLabel(dist))+'</b> لكنه على مسافة <b>'+fmt(near.distance)+' مترًا</b> فقط من حد <b>'+esc(districtLabel(near.name))+'</b>.'
        +(planDist?'<br>حي خطتك الحالية: <b>'+esc(districtLabel(planDist))+'</b>':'')
        +'<br>إلى أي حي تريد تثبيت الزبون؟</p></div>'
        +'<div class="menu-list">'
        +'<button class="btn '+(suggested===near.name?'amber':'ghost')+'" onclick="closeSheet();applyPickedDistrict(window._borderPick.prefix,window._borderPick.d2,window._borderPick.p,window._borderPick.info,true)">تثبيت في '+esc(districtLabel(near.name))+' (تعديل الحد تلقائيًا)</button>'
        +'<button class="btn '+(suggested===dist?'primary':'ghost')+'" onclick="closeSheet();applyPickedDistrict(window._borderPick.prefix,window._borderPick.d1,window._borderPick.p,window._borderPick.info,false)">تثبيت في '+esc(districtLabel(dist))+' (إبقاء الحدود كما هي)</button>'
        +'</div>');
      return;
    }
    if(dist){
      applyPickedDistrict(prefix,dist,p,info,false);
    }else{
      if(info)info.innerHTML='الإحداثيات: <span class="ltr">'+p.lat.toFixed(5)+', '+p.lng.toFixed(5)+'</span> — دقة '+fmt(Math.round(p.acc))+' م';
      toast('التُقط موقعك الحالي بدقة '+fmt(Math.round(p.acc))+' م');
    }
  }).catch(function(e){if(info)info.textContent='لم يُلتقط الموقع بعد';toast(e.message);});
};
function districtAtPoint(lat,lng){
  var names=Object.keys(DISTRICT_GEO);
  for(var i=0;i<names.length;i++){
    var ring=DISTRICT_GEO[names[i]].r;
    if(ring&&ring.length>2&&pointInRing([lat,lng],ring))return names[i];
  }
  var best=null,bestD=1e18;
  Object.keys(COORDS).forEach(function(n){
    var c=COORDS[n];if(!c)return;
    var d=haversineM(lat,lng,c[0],c[1]);
    if(d<bestD){bestD=d;best=n;}
  });
  return bestD<=3000?best:null;
}
/* ===== السياق: الشركة والدور من الحساب، بلا منتقي شركة ===== */
function normCtx(d){
  if(Array.isArray(d))d=d[0];
  if(!d||typeof d!=='object')return null;
  var pr=d.profile||{},co=d.company||{},ro=d.role||{};
  return{company_id:d.company_id||co.id||pr.company_id||null,
    company_name:d.company_name||co.name||'',
    profile_id:d.profile_id||pr.id||d.id||null,
    full_name:d.full_name||pr.full_name||d.name||'',
    phone:d.phone||pr.phone||'',email:d.email||pr.email||'',
    role_code:d.role_code||ro.code||(typeof d.role==='string'?d.role:'')||'',
    section_id:d.section_id||pr.section_id||null,section_name:d.section_name||'',
    status:d.status||((d.company_id||co.id)?'active':'none'),
    join_code:co.join_code||'',
    is_platform_admin:!!d.is_platform_admin};
}
async function loadContext(){var d=await rpc('my_context',{});ctx=normCtx(d);return ctx;}
function roleKey(code){return code==='general_manager'?'manager':code==='supervisor'?'supervisor':'rep';}
function daysAgoOf(ts){if(!ts)return 999;var d=new Date(ts);var t=new Date();t.setHours(0,0,0,0);d.setHours(0,0,0,0);return Math.max(0,Math.round((t-d)/86400000));}
function whenLabel(ts){var n=daysAgoOf(ts);if(n===0)return 'اليوم';if(n===1)return 'أمس';return gregDate(n);}
function timeLabel(ts){if(!ts)return '';var d=new Date(ts);return whenLabel(ts)+' '+String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0');}
async function safeRest(table,query){try{return await rest(table,query)||[];}catch(e){return[];}}
/* تحميل كل بيانات الشركة الحية وتحويلها لأشكال التخيلية نفسها (معرّفات محلية رقمية + _uuid) */
async function loadAll(rerender){
  if(!ctx||!ctx.company_id)return;
  var cid=ctx.company_id;
  var jobs={
    company:safeRest('companies','select=*&id=eq.'+cid),
    settings:safeRest('company_settings','select=*&company_id=eq.'+cid),
    profiles:safeRest('profiles','select=id,company_id,role_id,full_name,phone,email,section_id,tour_mode,is_active,last_login_at,created_at&company_id=eq.'+cid+'&deleted_at=is.null&order=full_name.asc'),
    roles:safeRest('roles','select=id,code,name_ar&order=sort_order.asc'),
    cities:safeRest('cities','select=id,name_ar&order=name_ar.asc'),
    sections:safeRest('sections','select=id,company_id,city_id,name_ar,sort_order&order=sort_order.asc'),
    neighborhoods:safeRest('neighborhoods_geo','select=id,section_id,parent_neighborhood_id,name_ar,center_lat,center_lng,boundary_geojson,boundary_source,sort_order,is_branching&order=sort_order.asc,name_ar.asc&limit=3000'),
    categories:safeRest('customer_categories','select=id,name_ar,color,icon,default_price_level,sort_order,is_active&company_id=eq.'+cid+'&deleted_at=is.null&order=sort_order.asc'),
    customers:safeRest('customers','select=id,name,owner_name,category_id,main_phone,neighborhood_id,street_address,nearest_landmark,lat,lng,location_accuracy_m,preferred_visit_weekday,preferred_delivery_type,delivery_from,delivery_to,notes,is_general_account,is_active,created_by,created_at&company_id=eq.'+cid+'&deleted_at=is.null&order=name.asc&limit=2000'),
    contacts:safeRest('customer_contacts','select=id,customer_id,contact_role_id,full_name,personal_phone,same_as_main_phone,is_primary,sort_order&company_id=eq.'+cid+'&deleted_at=is.null&order=sort_order.asc&limit=4000'),
    contactRoles:safeRest('contact_roles','select=id,name_ar&order=sort_order.asc'),
    repAccounts:safeRest('customer_rep_accounts','select=id,customer_id,representative_id,credit_ceiling,is_active&company_id=eq.'+cid+'&limit=4000'),
    balances:safeRest('account_balances','select=customer_id,representative_id,credit_ceiling,balance,last_transaction_at&company_id=eq.'+cid+'&limit=4000'),
    visitCodes:safeRest('customer_visit_codes','select=id,customer_id,short_reference,status,generated_at,delivered_at,activated_at&company_id=eq.'+cid+'&order=generated_at.desc&limit=2000'),
    payMethods:safeRest('customer_payment_methods','select=customer_id,method&company_id=eq.'+cid+'&limit=4000'),
    visits:safeRest('visits','select=id,customer_id,representative_id,outcome_code,no_order_reason_id,postponed_to,closed_reason,note,lat,lng,accuracy_m,visited_at,proof_method,match_distance_m,match_status&company_id=eq.'+cid+'&deleted_at=is.null&order=visited_at.desc&limit=1000'),
    reasons:safeRest('no_order_reasons','select=id,name_ar,sort_order&order=sort_order.asc'),
    items:safeRest('items','select=id,name_ar,item_category_id,barcode,base_unit_id,wholesale_price,half_wholesale_price,consumer_price,is_active&company_id=eq.'+cid+'&deleted_at=is.null&order=name_ar.asc&limit=2000'),
    itemCats:safeRest('item_categories','select=id,name_ar&company_id=eq.'+cid+'&deleted_at=is.null&order=sort_order.asc'),
    itemUnits:safeRest('item_units','select=id,item_id,unit_id,conversion_factor,barcode,is_default_sale_unit,wholesale_price,half_wholesale_price,consumer_price&company_id=eq.'+cid+'&limit=4000'),
    units:safeRest('units_of_measure','select=id,name_ar,code,sort_order&order=sort_order.asc'),
    itemCosts:safeRest('item_costs','select=item_id,purchase_price,min_sale_price&company_id=eq.'+cid+'&limit=2000'),
    invoices:safeRest('invoices','select=id,invoice_number,kind,customer_id,representative_id,settlement_type,payment_method,subtotal,discount_amount,total,status,issued_at,cancelled_by,cancel_reason,note&company_id=eq.'+cid+'&order=issued_at.desc&limit=1000'),
    invoiceItems:safeRest('invoice_items','select=id,invoice_id,item_id,item_unit_id,quantity,base_quantity,unit_price,price_level,line_total,sort_order&company_id=eq.'+cid+'&order=sort_order.asc&limit=5000'),
    payments:safeRest('payments','select=id,customer_id,invoice_id,amount,method,reference,paid_at,received_by,note,receipt_number,cancelled_at&company_id=eq.'+cid+'&order=paid_at.desc&limit=1000'),
    cheques:safeRest('cheques','select=id,customer_id,invoice_id,received_by,cheque_number,bank_name,amount,due_date,status&company_id=eq.'+cid+'&order=due_date.asc&limit=500'),
    expenses:safeRest('expenses','select=id,category_id,created_by,amount,expense_date,description,status,payment_method&company_id=eq.'+cid+'&deleted_at=is.null&order=expense_date.desc&limit=500'),
    expenseCats:safeRest('expense_categories','select=id,name_ar&company_id=eq.'+cid+'&deleted_at=is.null&order=sort_order.asc'),
    plans:safeRest('distribution_plans','select=id,name,representative_id,section_id,weekday,status,notes&company_id=eq.'+cid+'&deleted_at=is.null&order=weekday.asc&limit=500'),
    planNb:safeRest('plan_neighborhoods','select=plan_id,neighborhood_id,sort_order&company_id=eq.'+cid+'&limit=2000'),
    planCust:safeRest('plan_customers','select=plan_id,customer_id,sort_order&company_id=eq.'+cid+'&limit=5000'),
    planEx:safeRest('plan_exceptions','select=id,plan_id,representative_id,exception_date,exception_type,reason&company_id=eq.'+cid+'&order=exception_date.asc&limit=200'),
    warehouses:safeRest('warehouses','select=id,name_ar,address,is_main,is_active&company_id=eq.'+cid+'&deleted_at=is.null'),
    vehicles:safeRest('vehicles','select=id,name_ar,plate_number,representative_id,warehouse_id,is_active&company_id=eq.'+cid+'&deleted_at=is.null'),
    stock:safeRest('stock_balances','select=item_id,location_type,warehouse_id,vehicle_id,quantity&company_id=eq.'+cid+'&limit=5000'),
    movements:safeRest('inventory_movements','select=id,item_id,location_type,warehouse_id,vehicle_id,movement_type,quantity,created_by,note,created_at&company_id=eq.'+cid+'&order=created_at.desc&limit=500'),
    loadOrders:safeRest('loading_orders','select=id,representative_id,vehicle_id,warehouse_id,status,requested_at,note&company_id=eq.'+cid+'&order=requested_at.desc&limit=300'),
    loadOrderItems:safeRest('loading_order_items','select=id,loading_order_id,item_id,requested_quantity,approved_quantity,loaded_quantity&company_id=eq.'+cid+'&limit=2000'),
    returns:safeRest('stock_return_documents','select=id,document_type,vehicle_id,warehouse_id,customer_id,invoice_id,created_by,status,note,created_at&company_id=eq.'+cid+'&order=created_at.desc&limit=300'),
    returnItems:safeRest('stock_return_items','select=id,stock_return_document_id,item_id,quantity,condition,note&company_id=eq.'+cid+'&limit=2000'),
    notifications:safeRest('notifications','select=id,type,title_ar,body_ar,target_type,target_id,is_read,is_critical,created_at&company_id=eq.'+cid+'&order=created_at.desc&limit=200'),
    requests:safeRest('account_requests','select=id,user_id,full_name,phone,email,requested_role,status,created_at&company_id=eq.'+cid+'&order=created_at.desc&limit=200'),
    permissions:safeRest('permissions','select=id,code,name_ar,category_ar,sort_order&order=sort_order.asc'),
    rolePerms:safeRest('role_permissions','select=role_id,permission_id,is_granted&company_id=eq.'+cid+'&limit=500'),
    supervisorReps:safeRest('supervisor_representatives','select=supervisor_id,representative_id,ended_at&company_id=eq.'+cid+'&limit=500'),
    tours:safeRest('tours','select=id,representative_id,plan_id,section_id,status,started_at,ended_at,distance_m&company_id=eq.'+cid+'&order=started_at.desc&limit=200'),
    geoRequests:safeRest('geography_requests','select=id,requested_by,request_type,proposed_name_ar,status,created_at&company_id=eq.'+cid+'&order=created_at.desc&limit=100'),
    followups:safeRest('customer_followups','select=id,customer_id,representative_id,due_date,reason_type,note,status&company_id=eq.'+cid+'&order=due_date.asc&limit=300'),
    dayClosures:safeRest('day_closures','select=id,representative_id,closure_date,status,cash_counted_amount,cash_expected_amount,cash_difference_amount,confirmed_by&company_id=eq.'+cid+'&order=closure_date.desc&limit=100'),
    targets:safeRest('rep_targets','select=representative_id,period_start,period_end,target_visits,target_sales_amount&company_id=eq.'+cid+'&order=period_start.desc&limit=100'),
    subscriptions:safeRest('company_subscriptions','select=id,plan_id,status,starts_at,ends_at,grace_ends_at,limits_snapshot&company_id=eq.'+cid+'&order=created_at.desc&limit=5'),
    streets:safeRest('streets','select=id,neighborhood_id,name_ar&limit=1000'),
    subPlans:safeRest('subscription_plans','select=id,code,name_ar,price,max_representatives&order=sort_order.asc')
  };
  var keys=Object.keys(jobs);
  var vals=await Promise.all(keys.map(function(k){return jobs[k];}));
  keys.forEach(function(k,i){DB[k]=vals[i];});
  mapLiveData();
  liveReady=true;
  state.lastSync=lstore('captain-last-sync')||'—';
  state.syncQueue=syncTotalCount();
  if(rerender)renderScreen(state.screen);
}
function byId(rows){var m={};(rows||[]).forEach(function(r){m[r.id]=r;});return m;}
function ringFromGeoJSON(g){
  if(!g)return null;
  var coords=null;
  if(g.type==='Polygon')coords=g.coordinates&&g.coordinates[0];
  else if(g.type==='MultiPolygon')coords=g.coordinates&&g.coordinates[0]&&g.coordinates[0][0];
  else if(Array.isArray(g))coords=g;
  if(!coords||coords.length<3)return null;
  return coords.map(function(pt){return [Number(pt[1]),Number(pt[0])];});
}
var SECTION_KEY_BY_NAME={'أحياء حمص الشرقية':'east','أحياء حمص الغربية':'west','ريف حمص':'rural'};
function mapLiveData(){
  var roleMap=byId(DB.roles);
  var st=(DB.settings||[])[0]||{};
  var sub=(DB.subscriptions||[])[0]||{};
  var subPlan=(DB.subPlans||[]).filter(function(p){return p.id===sub.plan_id;})[0]||{};
  var cityName=st.default_city_name||'';
  /* الاعتماد الحصري على القاعدة الحية (operating_cities من الإعداد الأولي أو لوحة إدارة الشركات) */
  var opCities=(Array.isArray(st.operating_cities)&&st.operating_cities.length)
    ?st.operating_cities.filter(Boolean)
    :(cityName?[cityName]:[]);
  if(opCities.length)lstore('captain-operating-cities',opCities);
  var cityNameById={};
  (DB.cities||[]).forEach(function(c){cityNameById[c.id]=c.name_ar;});
  var GOV_CENTERS={
    'دمشق':[33.5138,36.2765],'ريف دمشق':[33.4800,36.3200],'حلب':[36.2021,37.1343],
    'حمص':[34.7324,36.7137],'حماة':[35.1318,36.7578],'اللاذقية':[35.5317,35.7901],
    'طرطوس':[34.8890,35.8866],'إدلب':[35.9306,36.6339],'دير الزور':[35.3359,40.1408],
    'الرقة':[35.9528,39.0088],'الحسكة':[36.5025,40.7477],'درعا':[32.6253,36.1051],
    'السويداء':[32.7089,36.5695],'القنيطرة':[33.1256,35.8241]
  };
  var allowedGovs=opCities.length?opCities:(cityName?[cityName]:[]);
  CITIES=allowedGovs.filter(function(g){return GOV_CENTERS[g];}).map(function(g){return [g,GOV_CENTERS[g][0],GOV_CENTERS[g][1]];});
  if(!CITIES.length&&cityName&&GOV_CENTERS[cityName])CITIES=[[cityName,GOV_CENTERS[cityName][0],GOV_CENTERS[cityName][1]]];

  var secRows=(DB.sections||[]).filter(function(s){return !s.company_id||s.company_id===ctx.company_id;});
  var secKey={}; /* uuid -> east/west/rural/... */
  SECTIONS=[];
  secRows.forEach(function(s){
    var realCity=cityNameById[s.city_id]||'حمص';
    /* عرض أقسام المحافظات المسموحة للشركة فقط */
    if(opCities.length&&opCities.indexOf(realCity)<0)return;
    var key=SECTION_KEY_BY_NAME[s.name_ar]||('sec-'+String(s.id).slice(0,8));
    secKey[s.id]=key;
    SECTIONS.push({id:key,_uuid:s.id,city:realCity,name:s.name_ar,dir:[0,0],districts:[]});
  });
  opCities.forEach(function(gov){
    if(!gov)return;
    var hasSec=SECTIONS.some(function(s){return s.city===gov;});
    if(!hasSec&&GOV_CENTERS[gov]){
      SECTIONS.push({id:'gov-'+gov,city:gov,name:'مناطق '+gov,dir:[0,0],districts:[gov]});
      if(!COORDS[gov])COORDS[gov]=GOV_CENTERS[gov];
    }
  });
  if(!SECTIONS.length&&CITIES.length)SECTIONS=[{id:'gov-'+(CITIES[0][0]),city:CITIES[0][0],name:'مناطق '+CITIES[0][0],dir:[0,0],districts:[CITIES[0][0]]}];
  DB._secKey=secKey;
  var nbMap={};
  (DB.neighborhoods||[]).forEach(function(n){
    nbMap[n.id]=n;
    var key=secKey[n.section_id];
    if(!key)return;
    var sec=SECTIONS.filter(function(s){return s.id===key;})[0];
    if(sec&&!n.parent_neighborhood_id&&sec.districts.indexOf(n.name_ar)<0)sec.districts.push(n.name_ar);
    if(n.center_lat!=null&&n.center_lng!=null)COORDS[n.name_ar]=[Number(n.center_lat),Number(n.center_lng)];
    var ring=ringFromGeoJSON(n.boundary_geojson);
    if(ring)DISTRICT_GEO[n.name_ar]={s:n.boundary_source==='osm'?'osm':'approx',r:ring};
    n._sectionKey=key;
  });
  DB._nb=nbMap;
  if(!CITIES.some(function(c){return c[0]===state.city;}))state.city=CITIES.length?CITIES[0][0]:'';
  var citySecs=SECTIONS.filter(function(s){return s.city===state.city;});
  if(!citySecs.some(function(s){return s.id===state.section;})){
    state.section=citySecs.length?citySecs[0].id:(SECTIONS.length?SECTIONS[0].id:'');
  }
  var curSec=state.section?secById(state.section):null;
  var curDists=curSec?allDistricts(curSec):[];
  if(curDists.length&&curDists.indexOf(state.district)<0){
    var withBoundary=curDists.filter(function(d){return DISTRICT_GEO[d];});
    state.district=withBoundary[0]||curDists[0]||state.district;
  }
  /* الشركة: بلا مدينة أو عملة مفروضة (تُطلب من المدير عند أول إعداد) */
  var co=(DB.company||[])[0]||{};
  COMPANY={id:co.id||ctx.company_id,_uuid:co.id||ctx.company_id,name:co.name||ctx.company_name||'',sector:'',city:cityName,operatingCities:opCities,
    phone:co.phone||'',address:co.address||'',invPrefix:st.invoice_number_prefix||'INV',
    joinCode:co.join_code||(ctx&&ctx.join_code)||'',
    manager:'',plan:subPlan.name_ar||'',planLimit:subPlan.max_representatives||0,repsUsed:0,
    status:co.status==='active'?'مفعلة':(co.status||''),renewal:sub.ends_at?String(sub.ends_at).slice(0,10):'',since:co.created_at?String(co.created_at).slice(0,4):'',
    currencyCode:co.currency_code||'',setupCompleted:st.setup_completed!==false};
  state.currencyUnit=st.currency_symbol||co.currency_code||'';
  if(cityName)state.city=cityName;
  if(st.decimal_places!=null)state.currencyDecimals=st.decimal_places;
  if(st.rounding_step!=null)state.currencyRound=Number(st.rounding_step)||1;
  if(st.default_report_paper)state.companyPaper={a4:'a4',thermal_80:'r80',thermal_58:'r58'}[st.default_report_paper]||'a4';
  if(st.default_invoice_paper)state.invoicePaper={a4:'a4',thermal_80:'r80',thermal_58:'r58'}[st.default_invoice_paper]||'r80';
  if(st.print_show_signature!=null)state.showSign=!!st.print_show_signature;
  if(st.print_footer_text)state.printFooter=st.print_footer_text;
  /* الفريق */
  ME=ctx.full_name||'';
  PEOPLE={};
  var profMap=byId(DB.profiles);
  DB._profiles=profMap;
  var supOf={};
  (DB.supervisorReps||[]).forEach(function(r){if(!r.ended_at)supOf[r.representative_id]=r.supervisor_id;});
  var todayTours={};
  (DB.tours||[]).forEach(function(t){if(daysAgoOf(t.started_at)===0&&!todayTours[t.representative_id])todayTours[t.representative_id]=t;});
  reps=(DB.profiles||[]).map(function(p){
    var code=(roleMap[p.role_id]||{}).code||'representative';
    var key=roleKey(code);
    PEOPLE[p.full_name]={role:key,_uuid:p.id};
    var tour=todayTours[p.id];
    var myVisits=(DB.visits||[]).filter(function(v){return v.representative_id===p.id&&daysAgoOf(v.visited_at)===0;});
    var mySales=(DB.invoices||[]).filter(function(i){return i.representative_id===p.id&&daysAgoOf(i.issued_at)===0&&i.status!=='cancelled';})
      .reduce(function(a,i){return a+Number(i.total||0);},0);
    return {name:p.full_name,_uuid:p.id,section:p.section_id?(secKey[p.section_id]||'all'):'all',
      _sectionUuid:p.section_id,tourMode:p.tour_mode==='fixed_plans'?'plan':'free',role:key,roleCode:code,
      status:!p.is_active?'موقوف':tour?(tour.status==='running'?'في جولة الآن':'أنهى جولته اليوم'):'لم يبدأ اليوم',
      online:!!(tour&&tour.status==='running'),visits:key==='rep'?String(myVisits.length):'—',
      sales:mySales,loc:'',supervisor:supOf[p.id]&&profMap[supOf[p.id]]?profMap[supOf[p.id]].full_name:'—',
      _supervisorUuid:supOf[p.id]||null,since:p.created_at?'منذ '+String(p.created_at).slice(0,4):'',
      active:!!p.is_active,phone:p.phone||'',email:p.email||''};
  });
  COMPANY.repsUsed=reps.filter(function(r){return r.role==='rep';}).length;
  var mgr=reps.filter(function(r){return r.role==='manager';})[0];
  if(mgr)COMPANY.manager=mgr.name;
  /* التصنيفات: من قاعدة الشركة، بأيقونات التخيلية بحسب الاسم */
  var CAT_ICON_BY_NAME={'ميني ماركت':'building','سوبر ماركت':'building','بقالية':'tag','نصف جملة':'box','جملة':'truck','كشك':'pin','صيدلية':'shield','مول':'building','سنتر':'layers','كافيه ومطعم':'star'};
  var CAT_ID_BY_NAME={'ميني ماركت':'mini','سوبر ماركت':'super','بقالية':'grocery','نصف جملة':'half','جملة':'wholesale','كشك':'kiosk','صيدلية':'pharmacy','مول':'mall','سنتر':'center','كافيه ومطعم':'cafe'};
  if((DB.categories||[]).length){
    CATS=DB.categories.map(function(c){
      return {id:CAT_ID_BY_NAME[c.name_ar]||('cat-'+String(c.id).slice(0,8)),_uuid:c.id,n:0,name:c.name_ar,
        color:c.color||'#0B3B4D',icon:c.icon||CAT_ICON_BY_NAME[c.name_ar]||'building',
        priceLevel:c.default_price_level||'half_wholesale',active:c.is_active!==false};
    });
  }
  DB._catByUuid=byId(DB.categories);
  /* المواد والمخزون */
  var unitMap=byId(DB.units);
  UNITS=(DB.units||[]).map(function(u){return u.name_ar;});
  if(!UNITS.length)UNITS=['طرد','كرتونة','صندوق','علبة','ربطة','كيس','درزن','حبة','قطعة','كيلو','غرام','ليتر','مل'];
  MATERIAL_CATS=(DB.itemCats||[]).map(function(c){return c.name_ar;});
  var costMap={};(DB.itemCosts||[]).forEach(function(c){costMap[c.item_id]=c;});
  var vehicleByRep={};(DB.vehicles||[]).forEach(function(v){if(v.representative_id)vehicleByRep[v.representative_id]=v;});
  DB._vehicleByRep=vehicleByRep;
  var myVehicle=vehicleByRep[ctx.profile_id];
  var whStock={},vanStockByVehicle={};
  (DB.stock||[]).forEach(function(s){
    if(s.location_type==='warehouse')whStock[s.item_id]=(whStock[s.item_id]||0)+Number(s.quantity||0);
    if(s.location_type==='vehicle'&&s.vehicle_id){
      vanStockByVehicle[s.vehicle_id]=vanStockByVehicle[s.vehicle_id]||{};
      vanStockByVehicle[s.vehicle_id][s.item_id]=Number(s.quantity||0);
    }
  });
  MATERIALS=(DB.items||[]).map(function(it,i){
    var units=(DB.itemUnits||[]).filter(function(u){return u.item_id===it.id;})
      .sort(function(a,b){return Number(b.conversion_factor||1)-Number(a.conversion_factor||1);});
    var def=units.filter(function(u){return u.is_default_sale_unit;})[0]||units[0];
    var sub=units.length?units[units.length-1]:null;
    var unitList=units.map(function(u){return {name:(unitMap[u.unit_id]||{}).name_ar||'قطعة',
      factor:Number(u.conversion_factor||1),_itemUnitUuid:u.id,_unitUuid:u.unit_id,
      wholesale:u.wholesale_price!=null?Number(u.wholesale_price):Number(it.wholesale_price||0),
      half:u.half_wholesale_price!=null?Number(u.half_wholesale_price):Number(it.half_wholesale_price||0),
      consumer:u.consumer_price!=null?Number(u.consumer_price):Number(it.consumer_price||0)};});
    if(!unitList.length)unitList=[{name:(unitMap[it.base_unit_id]||{}).name_ar||'قطعة',factor:1,
      _itemUnitUuid:null,_unitUuid:it.base_unit_id,wholesale:Number(it.wholesale_price||0),
      half:Number(it.half_wholesale_price||0),consumer:Number(it.consumer_price||0)}];
    var cost=costMap[it.id];
    return {id:'m'+(i+1),_uuid:it.id,code:it.barcode||'',name:it.name_ar,
      cat:((DB.itemCats||[]).filter(function(c){return c.id===it.item_category_id;})[0]||{}).name_ar||'أصناف أخرى',
      _catUuid:it.item_category_id,
      unit:def&&unitMap[def.unit_id]?unitMap[def.unit_id].name_ar:(unitMap[it.base_unit_id]||{}).name_ar||'قطعة',
      _unitUuid:def?def.unit_id:it.base_unit_id,_itemUnitUuid:def?def.id:null,
      subUnit:sub&&unitMap[sub.unit_id]?unitMap[sub.unit_id].name_ar:'قطعة',
      factor:def?Number(def.conversion_factor||1):1,units:unitList,
      buy:cost?Number(cost.purchase_price):null,
      wholesale:Number(it.wholesale_price||0),half:Number(it.half_wholesale_price||0),consumer:Number(it.consumer_price||0),
      active:it.is_active!==false,
      van:myVehicle?Number((vanStockByVehicle[myVehicle.id]||{})[it.id]||0):0,
      warehouse:Number(whStock[it.id]||0)};
  });
  VAN_STOCK={};
  reps.forEach(function(r){
    var v=vehicleByRep[r._uuid];
    if(!v||r.name===ME)return;
    VAN_STOCK[r.name]={};
    MATERIALS.forEach(function(m){VAN_STOCK[r.name][m.id]=Number((vanStockByVehicle[v.id]||{})[m._uuid]||0);});
  });
  /* أسباب عدم الطلب من القاعدة إن وجدت */
  if((DB.reasons||[]).length){
    DB._reasonUuidByName={};
    NO_ORDER_REASONS=DB.reasons.map(function(r){DB._reasonUuidByName[r.name_ar]=r.id;return [r.name_ar,''];});
  }
  mapCustomers();
  mapPlans();
  mapInvoices();
  mapFinance();
  mapNotifications();
  /* طلبات الجغرافيا والمتابعات */
  geoRequests=(DB.geoRequests||[]).map(function(g,i){
    return {id:i+1,_uuid:g.id,company:COMPANY.name,kind:g.request_type||'طلب جغرافيا',name:g.proposed_name_ar||'',
      where:'',by:(profMap[g.requested_by]||{}).full_name||'',
      status:g.status==='pending'?'بانتظار الاعتماد':g.status==='approved'?'معتمد':'مرفوض'};
  });
  followUps=(DB.followups||[]).filter(function(f){return f.status==='pending'||f.status==='open';}).map(function(f,i){
    var c=customers.filter(function(x){return x._uuid===f.customer_id;})[0];
    return {id:i+1,_uuid:f.id,customerId:c?c.id:null,rep:(profMap[f.representative_id]||{}).full_name||ME,
      date:f.due_date||datePlus(0),reason:f.reason_type||'',note:f.note||'',done:false};
  }).filter(function(f){return f.customerId;});
  syncItems=buildSyncItems();
  auditLog=[];
  proofLog={noProof:[],far:[]};
  (DB.visits||[]).forEach(function(v){
    var c=customers.filter(function(x){return x._uuid===v.customer_id;})[0];
    if(v.proof_method==='exception'||v.proof_method==='exception_approved'||v.match_status==='exception'){
      proofLog.noProof.push({customer:c?c.name:'',rep:(profMap[v.representative_id]||{}).full_name||'',
        reason:v.note||'زيارة بلا مسح',when:timeLabel(v.visited_at),approved:'مسجل'});
    }
    if(v.match_distance_m!=null&&Number(v.match_distance_m)>150){
      proofLog.far.push({customer:c?c.name:'',rep:(profMap[v.representative_id]||{}).full_name||'',
        distance:Math.round(Number(v.match_distance_m)),when:timeLabel(v.visited_at),note:v.note||''});
    }
  });
  /* صلاحيات الأدوار من القاعدة فوق مفاتيح التخيلية */
  applyRolePermissions();
}
function mapCustomers(){
  var profMap=DB._profiles||{};
  var roleNameById={};(DB.contactRoles||[]).forEach(function(r){roleNameById[r.id]=r.name_ar;});
  var balByCustRep={};
  (DB.balances||[]).forEach(function(b){balByCustRep[b.customer_id+'|'+b.representative_id]=b;});
  var codeByCust={};
  (DB.visitCodes||[]).forEach(function(v){if(!codeByCust[v.customer_id])codeByCust[v.customer_id]=v;});
  var payByCust={};
  (DB.payMethods||[]).forEach(function(p){payByCust[p.customer_id]=payByCust[p.customer_id]||[];payByCust[p.customer_id].push(p.method);});
  var todayPlanCust={};
  var weekday=new Date().getDay();
  var todayPlanIds=(DB.plans||[]).filter(function(p){return p.weekday===weekday;}).map(function(p){return p.id;});
  (DB.planCust||[]).forEach(function(pc){if(todayPlanIds.indexOf(pc.plan_id)>-1)todayPlanCust[pc.customer_id]=true;});
  var outcomeLabel={sold:'تم البيع',no_order:'لم يطلب',postponed:'تأجيل',closed:'محل مغلق'};
  customers=(DB.customers||[]).filter(function(c){return !c.is_general_account;}).map(function(c,i){
    var nb=(DB._nb||{})[c.neighborhood_id]||{};
    var catRow=(DB._catByUuid||{})[c.category_id];
    var cat=CATS.filter(function(x){return x._uuid===c.category_id;})[0]||CATS[0]||{id:'mini'};
    var myVisits=(DB.visits||[]).filter(function(v){return v.customer_id===c.id;});
    var last=myVisits[0];
    var todayVisit=myVisits.filter(function(v){return daysAgoOf(v.visited_at)===0;})[0];
    var status='unvisited';
    if(todayVisit)status=todayVisit.outcome_code==='closed'?'closed':'done';
    else if(todayPlanCust[c.id])status='waiting';
    var accounts=(DB.repAccounts||[]).filter(function(a){return a.customer_id===c.id&&a.is_active;}).map(function(a){
      var bal=balByCustRep[c.id+'|'+a.representative_id]||{};
      return {rep:(profMap[a.representative_id]||{}).full_name||'',_repUuid:a.representative_id,_uuid:a.id,
        balance:Number(bal.balance||0),credit:Number(a.credit_ceiling||bal.credit_ceiling||5000)};
    });
    var totalBal=accounts.reduce(function(a,x){return a+x.balance;},0);
    var code=codeByCust[c.id];
    var codeStatus=!code?'pending':code.status==='activated'?'active':(code.status==='delivered'||code.status==='printed')?'delivered':'pending';
    var lastInvoice=(DB.invoices||[]).filter(function(inv){return inv.customer_id===c.id&&inv.status!=='cancelled';})[0];
    var contacts=(DB.contacts||[]).filter(function(x){return x.customer_id===c.id;}).map(function(x){
      return {role:roleNameById[x.contact_role_id]||'صاحب المحل',name:x.full_name||'',
        phone:x.personal_phone||'',same:!!x.same_as_main_phone,_uuid:x.id};
    });
    if(!contacts.length)contacts=[{role:'صاحب المحل',name:c.owner_name||'',phone:c.main_phone||'',same:true}];
    var credit=accounts.length?Math.max.apply(null,accounts.map(function(a){return a.credit;})):5000;
    return {id:i+1,_uuid:c.id,name:c.name,owner:c.owner_name||'—',
      district:nb.name_ar||'',_nbUuid:c.neighborhood_id,section:nb._sectionKey||'east',
      cat:cat.id,_catUuid:c.category_id,phone:c.main_phone||'',
      street:c.street_address||c.nearest_landmark||'',balance:totalBal,credit:credit,
      lastDays:last?daysAgoOf(last.visited_at):999,status:status,
      lat:c.lat!=null?Number(c.lat):(COORDS[nb.name_ar]||[34.7324,36.7137])[0],
      lon:c.lng!=null?Number(c.lng):(COORDS[nb.name_ar]||[34.7324,36.7137])[1],
      code:codeStatus,_codeUuid:code?code.id:null,ref:code?code.short_reference:'',
      createdBy:(profMap[c.created_by]||{}).full_name||'',note:c.notes||'',
      pay:payByCust[c.id]&&payByCust[c.id].length?payByCust[c.id].map(function(m){return m==='check'?'cheque':m;}):['cash','transfer','credit'],
      debtDays:totalBal>0&&lastInvoice?daysAgoOf(lastInvoice.issued_at):0,
      lastOrderDays:lastInvoice?daysAgoOf(lastInvoice.issued_at):999,
      dormantReason:'',contacts:contacts,repAccounts:accounts,
      visits:myVisits.slice(0,30).map(function(v){
        return {result:outcomeLabel[v.outcome_code]||v.outcome_code,when:gregDate(daysAgoOf(v.visited_at)),
          by:(profMap[v.representative_id]||{}).full_name||'',
          proof:(v.proof_method==='code'||v.proof_method==='qr_scan')?'مسح الكود — '+(v.match_status==='matched'?'مطابق':'مسجل'):v.proof_method==='manual_reference'?'رقم مرجعي يدوي':(v.proof_method==='exception'||v.proof_method==='exception_approved')?'استثناء معتمد':'بلا إثبات',
          note:v.note||v.closed_reason||''};
      }),
      visitDay:c.preferred_visit_weekday!=null?WEEK_DAYS[c.preferred_visit_weekday]:todayName(),
      delivery:{any_time:'any',between:'range'}[c.preferred_delivery_type]||c.preferred_delivery_type||'any',_ready:true};
  });
  nextCustomerId=customers.length+1;
  GENERAL_ACCOUNTS=(DB.customers||[]).filter(function(c){return c.is_general_account;}).map(function(c){
    var bal=(DB.balances||[]).filter(function(b){return b.customer_id===c.id;})
      .reduce(function(a,b){return a+Number(b.balance||0);},0);
    return {id:'g-'+String(c.id).slice(0,8),_uuid:c.id,name:c.name,balance:bal};
  });
  CATS.forEach(function(cat){cat.n=customers.filter(function(c){return c.cat===cat.id;}).length;});
  if(state.customerId&&!customers.some(function(c){return c.id===state.customerId;}))state.customerId=customers.length?customers[0].id:null;
}
function mapPlans(){
  var profMap=DB._profiles||{};
  var weekday=new Date().getDay();
  plans=(DB.plans||[]).map(function(p,i){
    var dists=(DB.planNb||[]).filter(function(x){return x.plan_id===p.id;})
      .sort(function(a,b){return (a.sort_order||0)-(b.sort_order||0);})
      .map(function(x){return ((DB._nb||{})[x.neighborhood_id]||{}).name_ar;}).filter(Boolean);
    var custIds=(DB.planCust||[]).filter(function(x){return x.plan_id===p.id;}).map(function(x){return x.customer_id;});
    var done=custIds.filter(function(cid){
      return (DB.visits||[]).some(function(v){return v.customer_id===cid&&daysAgoOf(v.visited_at)===0&&v.representative_id===p.representative_id;});
    }).length;
    var tour=(DB.tours||[]).filter(function(t){return t.plan_id===p.id&&daysAgoOf(t.started_at)===0;})[0];
    return {id:i+1,_uuid:p.id,name:p.name,day:p.weekday!=null?WEEK_DAYS[p.weekday]:todayName(),_weekday:p.weekday,
      rep:(profMap[p.representative_id]||{}).full_name||'',_repUuid:p.representative_id,
      section:p.section_id?((DB._secKey||{})[p.section_id]||'east'):'east',
      districts:dists,customers:custIds.length,done:done,
      status:tour&&tour.status==='running'?'جارية الآن':p.weekday===weekday?'اليوم':'مجدولة'};
  });
  planExceptions=(DB.planEx||[]).map(function(e,i){
    return {id:i+1,_uuid:e.id,date:e.exception_date,
      rep:e.representative_id?(profMap[e.representative_id]||{}).full_name||'':'كل المندوبين',
      reason:e.exception_type||'استثناء',note:e.reason||''};
  });
}
function mapInvoices(){
  var profMap=DB._profiles||{};
  var custByUuid={};customers.forEach(function(c){custByUuid[c._uuid]=c;});
  var matByUuid={};MATERIALS.forEach(function(m){matByUuid[m._uuid]=m;});
  var returnsByInvoice={};
  (DB.returns||[]).forEach(function(r){
    if(!r.invoice_id)return;
    var val=(DB.returnItems||[]).filter(function(x){return x.stock_return_document_id===r.id;})
      .reduce(function(a,x){var m=matByUuid[x.item_id];return a+Number(x.quantity||0)*(m?m.half:0);},0);
    returnsByInvoice[r.invoice_id]=(returnsByInvoice[r.invoice_id]||0)+val;
  });
  invoicesLog=(DB.invoices||[]).map(function(inv){
    var c=custByUuid[inv.customer_id];
    var pays=(DB.payments||[]).filter(function(p){return p.invoice_id===inv.id&&!p.cancelled_at;});
    return {no:Number(inv.invoice_number||0),_uuid:inv.id,
      type:c?'عميل':'زبون نقدي',who:c?c.name:'زبون نقدي',
      customerId:c?c.id:null,_customerUuid:inv.customer_id,
      district:c?c.district:'',rep:(profMap[inv.representative_id]||{}).full_name||'',
      pay:inv.payment_method||inv.settlement_type||'cash',
      total:Number(inv.total||0),paid:pays.reduce(function(a,p){return a+Number(p.amount||0);},0),
      returnsValue:returnsByInvoice[inv.id]||0,
      daysAgo:daysAgoOf(inv.issued_at),date:gregDate(daysAgoOf(inv.issued_at)),
      status:inv.status==='cancelled'?'cancelled':undefined,
      cancelledBy:inv.cancelled_by?(profMap[inv.cancelled_by]||{}).full_name||'':'',
      cancelReason:inv.cancel_reason||'',
      lineItems:(DB.invoiceItems||[]).filter(function(x){return x.invoice_id===inv.id;}).map(function(x){
        var m=matByUuid[x.item_id];
        return {mat:m?m.id:'m1',qty:Number(x.quantity||0),price:Number(x.unit_price||0)};
      }),
      payments:pays.map(function(p){
        return {amount:Number(p.amount||0),method:p.method,when:whenLabel(p.paid_at),
          by:(profMap[p.received_by]||{}).full_name||'',receiptNo:p.receipt_number};
      })};
  });
  var maxNo=invoicesLog.reduce(function(a,i){return Math.max(a,i.no||0);},0);
  state.invNo=maxNo+1;
}
function mapFinance(){
  var profMap=DB._profiles||{};
  var custByUuid={};customers.forEach(function(c){custByUuid[c._uuid]=c;});
  var invNoByUuid={};invoicesLog.forEach(function(i){invNoByUuid[i._uuid]=i.no;});
  var chequeStatus={received:'مستلم',deposited:'مستلم',cleared:'محصّل',collected:'محصّل',bounced:'مرتجع',due:'مستحق'};
  cheques=(DB.cheques||[]).map(function(ch,i){
    var c=custByUuid[ch.customer_id];
    var st=chequeStatus[ch.status]||ch.status||'مستلم';
    if(st==='مستلم'&&ch.due_date&&ch.due_date<datePlus(0))st='مستحق';
    return {id:i+1,_uuid:ch.id,customer:c?c.name:'',_customerUuid:ch.customer_id,
      bank:ch.bank_name||'—',amount:Number(ch.amount||0),due:ch.due_date||datePlus(0),
      status:st,invoiceNo:ch.invoice_id?invNoByUuid[ch.invoice_id]||null:null,
      rep:(profMap[ch.received_by]||{}).full_name||''};
  });
  var expCatById={};(DB.expenseCats||[]).forEach(function(c){expCatById[c.id]=c.name_ar;});
  if((DB.expenseCats||[]).length)EXPENSE_CATS=DB.expenseCats.map(function(c){return c.name_ar;});
  expensesLog=(DB.expenses||[]).map(function(e,i){
    return {id:i+1,_uuid:e.id,title:e.description||'مصروف',cat:expCatById[e.category_id]||'أخرى',
      _catUuid:e.category_id,amount:Number(e.amount||0),method:e.payment_method||'cash',
      when:whenLabel(e.expense_date),by:(profMap[e.created_by]||{}).full_name||'',status:e.status};
  });
  var matByUuid={};MATERIALS.forEach(function(m){matByUuid[m._uuid]=m;});
  returnsLog=[];
  (DB.returns||[]).forEach(function(r){
    var c=custByUuid[r.customer_id];
    (DB.returnItems||[]).filter(function(x){return x.stock_return_document_id===r.id;}).forEach(function(x,i){
      var m=matByUuid[x.item_id];
      returnsLog.push({id:returnsLog.length+1,_uuid:r.id,customer:c?c.name:'—',mat:m?m.id:'m1',
        qty:Number(x.quantity||0),reason:x.note||x.condition||r.note||'مرتجع',
        when:whenLabel(r.created_at),invoiceNo:r.invoice_id?invNoByUuid[r.invoice_id]||null:null,
        value:Number(x.quantity||0)*(m?m.half:0),rep:(profMap[r.created_by]||{}).full_name||''});
    });
  });
  vanLoads=(DB.movements||[]).filter(function(m){return m.location_type==='vehicle'&&Number(m.quantity||0)>0;}).map(function(m,i){
    var mat=matByUuid[m.item_id];
    var veh=(DB.vehicles||[]).filter(function(v){return v.id===m.vehicle_id;})[0]||{};
    return {id:i+1,_uuid:m.id,mat:mat?mat.id:'m1',qty:Number(m.quantity||0),when:timeLabel(m.created_at),
      by:(profMap[m.created_by]||{}).full_name||'',rep:veh.representative_id?(profMap[veh.representative_id]||{}).full_name||'':''};
  });
  loadOrders=[];
  (DB.loadOrders||[]).forEach(function(o){
    (DB.loadOrderItems||[]).filter(function(x){return x.loading_order_id===o.id;}).forEach(function(x){
      var mat=matByUuid[x.item_id];
      loadOrders.push({id:loadOrders.length+1,_uuid:o.id,_itemUuid:x.id,
        rep:(profMap[o.representative_id]||{}).full_name||'',mat:mat?mat.id:'m1',
        qty:Number(x.requested_quantity||0),
        status:o.status==='requested'?'بانتظار التحميل':o.status==='loaded'||o.status==='approved'?'حُمّلت':o.status==='rejected'?'مرفوضة':o.status==='cancelled'?'ملغاة':o.status,
        when:timeLabel(o.requested_at),by:(profMap[o.representative_id]||{}).full_name||'',note:o.note||''});
    });
  });
}
function mapNotifications(){
  var iconByType={credit:'alert',tour:'route',sync:'sync',plan:'plan',code:'qr',cheque:'money',account:'users'};
  notifications=(DB.notifications||[]).map(function(n,i){
    var c=customers.filter(function(x){return x._uuid===n.target_id;})[0];
    return {id:i+1,_uuid:n.id,critical:!!n.is_critical,icon:iconByType[n.type]||'bell',
      title:n.title_ar||'',body:n.body_ar||'',when:timeLabel(n.created_at),
      read:!!n.is_read,target:n.target_type==='customer'?'profile':(n.target_type||'home'),
      customerId:c?c.id:null,owner:ME};
  });
  /* طلبات الحسابات المعلقة تصل المدير كإشعار وإدارة من قسم الإدارة */
  if(state.viewRole==='manager'){
    (DB.requests||[]).filter(function(r){return r.status==='pending';}).forEach(function(r){
      notifications.unshift({id:9000+notifications.length,_requestUuid:r.id,critical:true,icon:'users',
        title:'طلب حساب جديد',body:r.full_name+' — '+(r.requested_role==='supervisor'?'مشرف':'مندوب')+' بانتظار موافقتك',
        when:timeLabel(r.created_at),read:false,target:'employees',customerId:null,owner:ME});
    });
  }
}
var PERM_CODE_BY_MOCK={addCustomer:'customer.create',deleteCustomer:'customer.edit',editCustomer:'customer.edit',
  editContacts:'customer.edit',addSubAccount:'customer.edit',recordVisit:'invoice.create',editCredit:'credit_ceiling.edit',
  freeTour:'plan.manage',viewOthersBalances:'reports.view',createAccounts:'staff.manage',managePlans:'plan.manage',
  manageCategories:'customer_categories.manage',manageMaterials:'items.manage',setPaymentRules:'company_settings.manage',
  approveNoScan:'day_closure.confirm',rotateCode:'visit_code.rotate'};
function applyRolePermissions(){
  var roleByCode={};(DB.roles||[]).forEach(function(r){roleByCode[r.code]=r.id;});
  var permCodeById={};(DB.permissions||[]).forEach(function(p){permCodeById[p.id]=p.code;});
  ['supervisor','rep'].forEach(function(key){
    var roleId=roleByCode[key==='supervisor'?'supervisor':'representative'];
    var granted={};
    (DB.rolePerms||[]).forEach(function(rp){
      if(rp.role_id===roleId&&rp.is_granted)granted[permCodeById[rp.permission_id]]=true;
    });
    if(!Object.keys(granted).length)return; /* بلا صفوف: تبقى افتراضات التخيلية المعتمدة */
    Object.keys(PERM_CODE_BY_MOCK).forEach(function(mockId){
      state.perms[key][mockId]=!!granted[PERM_CODE_BY_MOCK[mockId]];
    });
  });
}
/* ===== الهوية والنطاق والأرقام: حية فقط ===== */
identity=function(){
  var sec=ctx&&ctx.section_id?(DB._secKey||{})[ctx.section_id]:null;
  var cityText=COMPANY.city||'';
  var sub=state.viewRole==='manager'?'الشركة كاملة'+(cityText?' — '+cityText:'')
    :state.viewRole==='supervisor'?'فريقي'+(cityText?' في '+cityText:'')
    :(sec?secById(sec).name:'نطاقي');
  return {name:ME||(ctx?ctx.full_name:''),role:state.viewRole,sub:sub};
};
function liveNumbers(period){
  var maxDays=period==='today'?0:period==='week'?6:29;
  var invs=visibleInvoices().filter(function(i){return i.daysAgo<=maxDays&&i.status!=='cancelled';});
  var sales=invs.reduce(function(a,i){return a+i.total;},0);
  var visitsToday=(DB.visits||[]).filter(function(v){return daysAgoOf(v.visited_at)<=maxDays;});
  var planned=plans.filter(function(p){return state.viewRole==='manager'||scopeRepNames().indexOf(p.rep)>-1;})
    .reduce(function(a,p){return a+p.customers;},0);
  var km=(DB.tours||[]).filter(function(t){return daysAgoOf(t.started_at)<=maxDays;})
    .reduce(function(a,t){return a+Number(t.distance_m||0)/1000;},0);
  var target=(DB.targets||[]).filter(function(t){return state.viewRole!=='rep'||t.representative_id===(ctx||{}).profile_id;})
    .reduce(function(a,t){return a+Number(t.target_sales_amount||0);},0);
  var results=[0,0,0,0];
  visitsToday.forEach(function(v){
    var idx={sold:0,no_order:1,postponed:2,closed:3}[v.outcome_code];
    if(idx!=null)results[idx]++;
  });
  return {sales:sales,target:target||sales,visits:visitsToday.length+' / '+planned,
    km:String(Math.round(km*10)/10),results:results};
}
roleNumbers=function(){return liveNumbers('today');};
/* ROLE_NUMBERS تستعملها التقارير بحسب الفترة: تُحسب حية عند كل تحميل */
function refreshRoleNumbers(){
  ROLE_NUMBERS={manager:{today:liveNumbers('today'),week:liveNumbers('week'),month:liveNumbers('month')},
    supervisor:{today:liveNumbers('today'),week:liveNumbers('week'),month:liveNumbers('month')},
    rep:{today:liveNumbers('today'),week:liveNumbers('week'),month:liveNumbers('month')}};
}
teamRepNames=function(){
  if(!ctx)return[];
  return reps.filter(function(r){return r._supervisorUuid===ctx.profile_id&&r.role==='rep';}).map(function(r){return r.name;});
};
scopeRepNames=function(){
  if(state.viewRole==='manager')return reps.filter(function(r){return r.role==='rep';}).map(function(r){return r.name;});
  if(state.viewRole==='supervisor')return teamRepNames().concat([ME]);
  return [ME];
};
scopeLabel=function(){
  if(state.viewRole==='manager')return 'الشركة كاملة — '+COMPANY.name;
  if(state.viewRole==='supervisor')return 'فريقي — '+(teamRepNames().join('، ')||'لا مندوبين بعد');
  return 'نطاقي أنا — '+ME;
};
allowedSections=function(city){
  var secs=citySections(city||state.city);
  if(state.viewRole==='manager')return secs;
  if(ctx&&ctx.section_id){
    var key=(DB._secKey||{})[ctx.section_id];
    var mine=secs.filter(function(s){return s.id===key;});
    if(mine.length)return mine;
  }
  return secs;
};
/* العزل الحقيقي في RLS: ما وصل من القاعدة هو نطاق الحساب */
visibleCustomers=function(list){return list.slice();};
visibleInvoices=function(){return invoicesLog.slice();};
visibleCheques=function(){return cheques.slice();};
visibleReturns=function(){return returnsLog.slice();};
visibleNotifications=function(){return notifications.slice();};
visibleExpenses=function(){return expensesLog.slice();};
ensureDetails=function(c){
  if(!c)return;
  if(c.debtDays==null)c.debtDays=0;
  if(c.lastOrderDays==null)c.lastOrderDays=999;
  if(c.dormantReason==null)c.dormantReason='';
  if(!c.contacts)c.contacts=[{role:'صاحب المحل',name:c.owner,phone:c.phone,same:true}];
  if(!c.repAccounts)c.repAccounts=[];
  if(!c.visits)c.visits=[];
  if(!c.visitDay)c.visitDay=todayName();
  if(!c.delivery)c.delivery='any';
  c._ready=true;
};
custById=function(id){
  for(var i=0;i<customers.length;i++)if(customers[i].id===id)return customers[i];
  return customers[0]||{id:null,name:'',district:state.district,section:state.section,cat:(CATS[0]||{}).id,
    phone:'',street:'',balance:0,credit:5000,lastDays:999,status:'unvisited',lat:34.7324,lon:36.7137,
    code:'pending',ref:'',createdBy:'',note:'',contacts:[],repAccounts:[],visits:[],visitDay:todayName(),delivery:'any',_ready:true};
};
matById=function(id){
  for(var i=0;i<MATERIALS.length;i++)if(MATERIALS[i].id===id)return MATERIALS[i];
  return MATERIALS[0]||{id:'m0',name:'لا مواد بعد',unit:'قطعة',subUnit:'قطعة',factor:1,buy:null,
    wholesale:0,half:0,consumer:0,active:false,van:0,warehouse:0,cat:'أصناف أخرى',code:''};
};
catById=function(id){
  for(var i=0;i<CATS.length;i++)if(CATS[i].id===id)return CATS[i];
  return CATS[0]||{id:'mini',name:'بقالية',color:'#0B3B4D',icon:'building',n:0};
};
/* ===== الدخول وإعداد الحساب المُهيكل: خطوة واحدة واضحة بلا خلط خيارات ===== */
state.authStep=state.authStep||'welcome'; /* welcome | signin | signup_choice | join_company | new_company */
state.loginBy=state.loginBy||'phone';
state.remember=true;
state.verifiedJoinCo=null; /* {id,name,code} */

function loginStatusFooter(){
  return '<div class="login-status"><div class="ls"><b>'+(navigator.onLine?'متصل':'لا اتصال')+'</b>حالة الاتصال</div>'
    +'<div class="ls"><b>'+esc(lstore('captain-last-sync')||'—')+'</b>آخر مزامنة</div>'
    +'<div class="ls"><b>'+fmt(syncTotalCount())+' عملية</b>طابور معلق</div></div>';
}

renderLogin=function(){
  var step=state.authStep||'welcome';
  var h='';
  if(step==='welcome'){
    h+='<div dir="rtl" class="card" style="text-align:center;margin-bottom:12px">'
      +'<div class="b700" style="font-size:16px;margin-bottom:4px">مرحباً بك في <bdi>Captain</bdi> كابتن</div>'
      +'<div class="muted fs12">اختر ما يناسبك للمتابعة</div></div>'
      +'<div class="menu-list">'
      +'<button class="btn amber" onclick="state.authStep=\'signin\';renderLogin()">لدي حساب — تسجيل الدخول</button>'
      +'<button class="btn primary" onclick="state.authStep=\'signup_choice\';renderLogin()">حساب جديد (شركة أو موظف)</button>'
      +'</div>';
  }else if(step==='signin'){
    h+='<div dir="rtl" style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">'
      +'<b style="font-size:15px">تسجيل الدخول</b>'
      +'<button class="linkbtn" onclick="state.authStep=\'welcome\';renderLogin()">رجوع</button></div>'
      +'';
    h+=field('الإيميل','<input class="input ltr" id="loginEmail" type="email" autocomplete="email" placeholder="name@example.com">');
    h+=field('كلمة المرور','<div class="rel"><input class="input" id="loginPass" type="password" autocomplete="current-password" aria-label="كلمة المرور"><button class="iconbtn light pass-eye" onclick="togglePass(\'loginPass\',this)" aria-label="إظهار كلمة المرور">'+ic('eye',20)+'</button></div>')
      +'<div class="switch-row"><div class="grow b700">تذكرني</div>'+switchHtml(state.remember!==false,'state.remember=!state.remember;this.classList.toggle(\'on\',state.remember)','تذكرني')+'</div>'
      +'<button class="btn amber" onclick="doLogin()">دخول</button>'
      +'<div class="sp12"></div>'
      +'<button class="btn ghost" onclick="googleSheet()">'+googleIcon(20)+' متابعة بحساب <bdi>Google</bdi></button>'
      +'<div class="center"><button class="linkbtn" onclick="forgotSheet()">نسيت كلمة المرور</button></div>';
  }else if(step==='signup_choice'){
    h+='<div dir="rtl" style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">'
      +'<b style="font-size:15px">إنشاء حساب جديد</b>'
      +'<button class="linkbtn" onclick="state.authStep=\'welcome\';renderLogin()">رجوع</button></div>'
      +'<div dir="rtl" class="card" style="margin-bottom:10px">'
      +'<div class="b700">1) موظف تابع لشركة</div>'
      +'<div class="muted fs12 mt4">تحتاج كود الشركة من مديرك. بعد التسجيل يبقى حسابك بانتظار موافقة مدير شركتك.</div>'
      +'<button class="btn primary mt8" onclick="state.authStep=\'join_company\';renderLogin()">الانضمام بكود الشركة</button></div>'
      +'<div dir="rtl" class="card">'
      +'<div class="b700">2) صاحب شركة جديدة</div>'
      +'<div class="muted fs12 mt4">ينشئ شركتك الخاصة ويدخلك كمدير عام بتجربة مجانية.</div>'
      +'<button class="btn amber mt8" onclick="state.authStep=\'new_company\';renderLogin()">إنشاء شركة جديدة</button></div>';
  }else if(step==='join_company'){
    var vco=state.verifiedJoinCo;
    h+='<div dir="rtl" style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">'
      +'<b style="font-size:15px">انضمام موظف بكود الشركة</b>'
      +'<button class="linkbtn" onclick="state.authStep=\'signup_choice\';renderLogin()">رجوع</button></div>'
      +field('كود الشركة (من مدير شركتك)','<div style="display:flex;gap:8px"><input class="input ltr" id="joinCodeInput" value="'+esc(vco?vco.code:'')+'" placeholder="ABC-123" style="text-transform:uppercase"><button class="btn primary sm" style="width:auto;white-space:nowrap" onclick="verifyJoinCode()">تحقق</button></div>');
    if(vco){
      h+='<div dir="rtl" class="card" style="border-color:var(--cap-green,#16794B);margin-bottom:10px">'
        +'<div class="b700" style="color:var(--cap-green,#16794B)">الشركة: '+esc(vco.name)+'</div>'
        +'<div class="muted fs12">الكود صحيح — أكمل بيانات حسابك أدناه</div></div>'
        +field('الاسم الكامل','<input class="input text-right" dir="rtl" id="rqName" placeholder="الاسم الكامل">')
        +field('رقم الجوال',phoneInputHtml('rqPhone',''))
        +field('الدور المطلوب',sel('rqRole',[['representative','مندوب'],['supervisor','مشرف']],'representative'))
        +field('الإيميل','<input class="input ltr" id="rqEmail" type="email" autocomplete="email" placeholder="name@example.com">')
        +field('كلمة المرور','<input class="input" id="rqPass" type="password" autocomplete="new-password">')
        +'<button class="btn amber" onclick="doSignupRequest()">إنشاء الحساب وإرساله لمدير الشركة</button>'
        +'<div class="sp12"></div>'
        +'<button class="btn ghost" onclick="doGoogleJoinCompany()">'+googleIcon(20)+' متابعة بحساب <bdi>Google</bdi> لهذه الشركة</button>'
        +'<div class="note12 mt8" dir="rtl">يصل طلبك إلى مدير شركة <b>'+esc(vco.name)+'</b> مباشرةً، ولا تدخل قبل موافقته.</div>';
    }
  }else if(step==='new_company'){
    h+='<div dir="rtl" style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">'
      +'<b style="font-size:15px">إنشاء شركة جديدة</b>'
      +'<button class="linkbtn" onclick="state.authStep=\'signup_choice\';renderLogin()">رجوع</button></div>'
      +field('اسم الشركة','<input class="input text-right" dir="rtl" id="suCompany" placeholder="اسم شركتك">')
      +field('اسم المدير العام','<input class="input text-right" dir="rtl" id="suName" placeholder="الاسم الكامل">')
      +field('رقم الجوال',phoneInputHtml('suPhone',''))
      +field('الإيميل','<input class="input ltr" id="suEmail" type="email" autocomplete="email" placeholder="name@example.com">')
      +field('كلمة المرور','<input class="input" id="suPass" type="password" autocomplete="new-password">')
      +'<button class="btn amber" onclick="doSignupCompany()">إنشاء الشركة والدخول مديرًا عامًا</button>'
      +'<div class="sp12"></div>'
      +'<button class="btn ghost" onclick="doGoogleNewCompany()">'+googleIcon(20)+' إنشاء الشركة بحساب <bdi>Google</bdi></button>';
  }
  h+=loginStatusFooter();
  document.getElementById('loginCard').innerHTML=h;
};

async function verifyJoinCode(){
  var code=(document.getElementById('joinCodeInput').value||'').trim().toUpperCase();
  if(!code){toast('أدخل كود الشركة أولاً');return;}
  try{
    toast('جارٍ التحقق من كود الشركة…');
    var res=await rpc('lookup_company_by_code',{p_code:code});
    if(!res||!res.found){
      state.verifiedJoinCo=null;
      toast('كود الشركة غير صحيح أو موقوف أو منتهي الصلاحية');
      renderLogin();return;
    }
    state.verifiedJoinCo={id:res.id,name:res.name,code:code};
    toast('تم التحقق: '+res.name);
    renderLogin();
  }catch(e){toast(humanizeError(e));}
}

function doGoogleJoinCompany(){
  if(!state.verifiedJoinCo){toast('تحقق من كود الشركة أولاً');return;}
  var name=(document.getElementById('rqName')&&document.getElementById('rqName').value||'').trim();
  var phone=document.getElementById('rqPhone')?phoneValue('rqPhone'):'';
  var role=(document.getElementById('rqRole')&&document.getElementById('rqRole').value)||'representative';
  lstore('captain-pending-onboarding',{mode:'request_code',join_code:state.verifiedJoinCo.code,company_name:state.verifiedJoinCo.name,full_name:name,phone:phone,role_code:role,oauth_flow:true,created_at:Date.now()});
  googleSheet();
}

function doGoogleNewCompany(){
  var company=(document.getElementById('suCompany')&&document.getElementById('suCompany').value||'').trim();
  var name=(document.getElementById('suName')&&document.getElementById('suName').value||'').trim();
  var phone=document.getElementById('suPhone')?phoneValue('suPhone'):'';
  if(!company||!name){toast('أدخل اسم الشركة واسم المدير أولاً');return;}
  if(!checkPhone('suPhone','رقم الجوال',true))return;
  lstore('captain-pending-onboarding',{mode:'company',company_name:company,full_name:name,phone:phone,oauth_flow:true,created_at:Date.now()});
  googleSheet();
}
function phoneToEmail(phone){return phone.replace(/\D/g,'')+'@phone.captain.local';}
function normalizeSyPhone(v){
  var d=String(v||'').replace(/[٠-٩]/g,function(c){return '٠١٢٣٤٥٦٧٨٩'.indexOf(c);}).replace(/\D/g,'');
  if(d.indexOf('00963')===0)d='0'+d.slice(5);
  else if(d.indexOf('963')===0&&d.length===12)d='0'+d.slice(3);
  return d;
}
function validSyPhone(v){return /^09\d{8}$/.test(normalizeSyPhone(v));}
doLogin=async function(){
  var pass=document.getElementById('loginPass').value;
  if(!pass){toast('أدخل كلمة المرور');return;}
  var email=(document.getElementById('loginEmail').value||'').trim();
  /* انتقالي: حسابات الجوال القديمة لا تُقفل قبل ربط إيميل */
  if(validSyPhone(email))email=phoneToEmail(normalizeSyPhone(email));
  if(email.indexOf('@')<0){toast('أدخل إيميلًا صحيحًا');return;}
  try{
    toast('جارٍ تسجيل الدخول…');
    var d=await authFetch('token?grant_type=password',{email:email,password:pass});
    saveSession(sessionFromAuth(d));
    await afterLogin();
  }catch(e){toast('تعذّر الدخول: '+e.message);}
};
function capPlugin(name){try{return window.Capacitor&&Capacitor.Plugins&&Capacitor.Plugins[name];}catch(e){return null;}}
async function ensureSessionUser(){
  if(!session||!session.access_token)return null;
  if(session.user&&session.user.id)return session.user;
  try{
    var u=await authFetch('user',null,'GET',session.access_token);
    if(u&&u.id){session.user=u;saveSession(session);}
    return u;
  }catch(e){return null;}
}
var _oauthBusy=false;
async function handleOAuthCallbackUrl(url){
  if(!url||_oauthBusy)return false;
  _oauthBusy=true;
  try{
    var hashIdx=url.indexOf('#');
    var qIdx=url.indexOf('?');
    var hash=hashIdx>=0?url.slice(hashIdx+1):'';
    var qs=qIdx>=0?url.slice(qIdx+1,hashIdx>=0?hashIdx:undefined):'';
    var hp=new URLSearchParams(hash);
    var qp=new URLSearchParams(qs);
    var err=hp.get('error_description')||qp.get('error_description')||hp.get('error')||qp.get('error');
    if(err){toast('تعذّر الدخول عبر Google: '+err);return true;}
    var at=hp.get('access_token');
    if(at){
      saveSession({access_token:at,refresh_token:hp.get('refresh_token')||null,
        expires_at:Date.now()+((Number(hp.get('expires_in'))||3600)*1000),user:null});
      await ensureSessionUser();
      var br=capPlugin('Browser');if(br&&br.close)br.close().catch(function(){});
      await afterLogin();
      return true;
    }
    if(qp.get('code')){
      toast('تعذّر إكمال الدخول عبر Google: الخادم أعاد رمز PKCE بدل الجلسة');
      return true;
    }
    return false;
  }finally{_oauthBusy=false;}
}
(function(){
  var app=capPlugin('App');
  if(app&&app.addListener){
    app.addListener('appUrlOpen',function(ev){
      if(ev&&ev.url&&ev.url.indexOf('auth-callback')>=0){
        handleOAuthCallbackUrl(ev.url).catch(function(e){toast('تعذّر إكمال الدخول: '+e.message);});
      }
    });
  }
})();
googleSheet=async function(){
  var isNative=Boolean(window.Capacitor&&Capacitor.isNativePlatform&&Capacitor.isNativePlatform());
  var redirect=isNative?'com.aymanmreay.captain://auth-callback':(window.location.origin+window.location.pathname);
  var url=SB_URL+'/auth/v1/authorize?provider=google&redirect_to='+encodeURIComponent(redirect);
  var br=capPlugin('Browser');
  toast('جارٍ فتح دخول Google…');
  if(isNative&&br&&br.open){
    try{await br.open({url:url,windowName:'_blank'});return;}catch(e){}
  }
  if(isNative){
    window.open(url,'_system');
  }else{
    window.location.href=url;
  }
};
forgotSheet=function(){
  openSheet('استعادة كلمة المرور','رابط الاستعادة يصلك على إيميلك',
    field('الإيميل','<input class="input ltr" id="forgotEmail" type="email" placeholder="name@example.com">')
    +'<button class="btn primary" onclick="sendReset()">إرسال رابط الاستعادة</button>');
};
sendReset=async function(){
  var email=(document.getElementById('forgotEmail').value||'').trim();
  if(!email){toast('أدخل الإيميل');return;}
  try{
    await authFetch('recover',{email:email});
    closeSheet();toast('إن كان الإيميل مسجلًا فسيصلك رابط استعادة كلمة المرور');
  }catch(e){toast('تعذّر الإرسال: '+e.message);}
};
async function signupAuth(email,pass,meta){
  var d=await authFetch('signup',{email:email,password:pass,data:meta||{}});
  if(d&&d.access_token){saveSession(sessionFromAuth(d));return true;}
  return false; /* تأكيد الإيميل مفعّل: لا جلسة بعد */
}
doSignupCompany=async function(){
  var company=document.getElementById('suCompany').value.trim();
  var name=document.getElementById('suName').value.trim();
  var email=document.getElementById('suEmail').value.trim();
  var pass=document.getElementById('suPass').value;
  if(!company||!name){toast('أدخل اسم الشركة واسم المدير');return;}
  if(!checkPhone('suPhone','رقم الجوال',true))return;
  if(!email||pass.length<6){toast('أدخل إيميلًا صحيحًا وكلمة مرور من 6 أحرف فأكثر');return;}
  var phone=phoneValue('suPhone');
  try{
    var hasSession=await signupAuth(email,pass,{full_name:name,phone:phone});
    if(!hasSession){
      lstore('captain-pending-onboarding',{mode:'company',company_name:company,full_name:name,phone:phone,email:email});
      toast('أُنشئ حسابك — أكّد إيميلك من الرسالة الواصلة ثم سجّل الدخول لتُنشأ شركتك');
      state.loginTab='data';state.loginBy='email';renderLogin();return;
    }
    await rpc('register_company',{p_company_name:company,p_manager_name:name,p_phone:phone});
    await afterLogin();
  }catch(e){toast('تعذّر إنشاء الشركة: '+e.message);}
};
doSignupRequest=async function(){
  if(!state.verifiedJoinCo){toast('تحقق من كود الشركة أولاً');return;}
  var name=document.getElementById('rqName').value.trim();
  var email=document.getElementById('rqEmail').value.trim();
  var pass=document.getElementById('rqPass').value;
  var role=document.getElementById('rqRole').value;
  if(!name){toast('أدخل الاسم الكامل');return;}
  if(!checkPhone('rqPhone','رقم الجوال',true))return;
  if(!email||pass.length<6){toast('أدخل إيميلًا صحيحًا وكلمة مرور من 6 أحرف فأكثر');return;}
  var phone=phoneValue('rqPhone');
  try{
    var hasSession=await signupAuth(email,pass,{full_name:name,phone:phone});
    var payload={mode:'request_code',join_code:state.verifiedJoinCo.code,company_name:state.verifiedJoinCo.name,full_name:name,phone:phone,email:email,role_code:role};
    if(!hasSession){
      lstore('captain-pending-onboarding',payload);
      toast('أُنشئ حسابك — أكّد إيميلك ثم سجّل الدخول ليُرسل طلبك إلى مدير '+state.verifiedJoinCo.name);
      state.authStep='signin';state.loginBy='email';renderLogin();return;
    }
    await completePendingOnboarding(payload);
    await afterLogin();
  }catch(e){toast('تعذّر إرسال الطلب: '+e.message);}
};
async function completePendingOnboarding(pending){
  var p=pending||lstore('captain-pending-onboarding');
  if(!p)return false;
  var curUid=session&&session.user&&session.user.id||null;
  var curEmail=((session&&session.user&&session.user.email)||'').toLowerCase();
  var uidMatch=Boolean(p.user_id&&curUid&&p.user_id===curUid);
  var emailMatch=Boolean(p.email&&curEmail&&p.email.toLowerCase()===curEmail);
  var oauthFresh=Boolean(p.oauth_flow&&p.created_at&&(Date.now()-p.created_at<15*60*1000));
  if((p.user_id&&!uidMatch)||(p.email&&!emailMatch)||(!p.user_id&&!p.email&&!pending&&!oauthFresh)){
    lstore('captain-pending-onboarding',null);
    return false;
  }
  try{
    if(p.mode==='company'){
      await rpc('register_company',{p_company_name:p.company_name,p_manager_name:p.full_name,p_phone:p.phone});
    }else if(p.mode==='request_code'&&p.join_code){
      var fallbackName=p.full_name||(session&&session.user&&session.user.user_metadata&&session.user.user_metadata.full_name)||'موظف جديد';
      await rpc('request_account_by_code',{
        p_join_code:p.join_code,p_full_name:fallbackName,
        p_phone:p.phone||'',p_email:p.email||(session&&session.user&&session.user.email)||'',
        p_requested_role:p.role_code||'representative'
      });
    }else{
      lstore('captain-pending-onboarding',null);
      return false;
    }
    lstore('captain-pending-onboarding',null);
    return true;
  }catch(e){toast('تعذّر إكمال الربط: '+e.message);return false;}
}
function openPostAuthOnboardingSheet(){
  openSheet('أكمل إعداد حسابك','اختر نوع حسابك للمتابعة',
    '<div dir="rtl" class="card" style="margin-bottom:10px">'
    +'<div class="b700">1) موظف تابع لشركة</div>'
    +'<div class="muted fs12 mt4">أدخل كود الشركة الذي أعطاك إياه مديرك لإرسال طلب الانضمام إليه.</div>'
    +field('كود الشركة','<input class="input ltr" id="poJoinCode" placeholder="ABC-123" style="text-transform:uppercase">')
    +field('الاسم الكامل','<input class="input text-right" dir="rtl" id="poEmpName" placeholder="اسمك الكامل">')
    +field('رقم الجوال','<input class="input ltr" id="poEmpPhone" placeholder="09XXXXXXXX">')
    +field('الدور المطلوب',sel('poEmpRole',[['representative','مندوب'],['supervisor','مشرف']],'representative'))
    +'<button class="btn primary" onclick="submitPostAuthJoin()">إرسال الطلب لمدير الشركة</button></div>'
    +'<div dir="rtl" class="card">'
    +'<div class="b700">2) إنشاء شركة جديدة</div>'
    +'<div class="muted fs12 mt4">تبدأ فوراً كمدير عام لشركتك الجديدة.</div>'
    +field('اسم الشركة','<input class="input text-right" dir="rtl" id="poCoName" placeholder="اسم شركتك">')
    +field('اسم المدير العام','<input class="input text-right" dir="rtl" id="poMgrName" placeholder="الاسم الكامل">')
    +field('رقم الجوال','<input class="input ltr" id="poMgrPhone" placeholder="09XXXXXXXX">')
    +'<button class="btn amber" onclick="submitPostAuthCompany()">إنشاء الشركة</button></div>'
    +'<div class="sp12"></div><button class="btn ghost" onclick="closeSheet();logout()">تسجيل الخروج</button>');
}
async function submitPostAuthJoin(){
  var code=(document.getElementById('poJoinCode').value||'').trim().toUpperCase();
  var name=(document.getElementById('poEmpName').value||'').trim();
  var phone=normalizeSyPhone(document.getElementById('poEmpPhone').value);
  var role=(document.getElementById('poEmpRole').value)||'representative';
  if(!code||!name){toast('أدخل كود الشركة واسمك الكامل');return;}
  if(!validSyPhone(phone)){toast('رقم الجوال غير صحيح — يجب أن يبدأ بـ 09 ويتكون من 10 أرقام');return;}
  try{
    await rpc('request_account_by_code',{p_join_code:code,p_full_name:name,p_phone:phone,p_requested_role:role});
    closeSheet();
    await afterLogin();
  }catch(e){toast('تعذّر إرسال الطلب: '+e.message);}
}
async function submitPostAuthCompany(){
  var company=(document.getElementById('poCoName').value||'').trim();
  var name=(document.getElementById('poMgrName').value||'').trim();
  var phone=normalizeSyPhone(document.getElementById('poMgrPhone').value);
  if(!company||!name){toast('أدخل اسم الشركة واسم المدير');return;}
  if(!validSyPhone(phone)){toast('رقم الجوال غير صحيح — يجب أن يبدأ بـ 09 ويتكون من 10 أرقام');return;}
  try{
    await rpc('register_company',{p_company_name:company,p_manager_name:name,p_phone:phone});
    closeSheet();
    await afterLogin();
  }catch(e){toast('تعذّر إنشاء الشركة: '+e.message);}
}
async function afterLogin(){
  try{await loadContext();}catch(e){ctx=null;}
  if(!ctx||!ctx.company_id){
    if(await completePendingOnboarding()){try{await loadContext();}catch(e){}}
  }
  if(ctx&&ctx.company_id&&(ctx.status==='active'||!ctx.status)){
    state.viewRole=roleKey(ctx.role_code);
    ME=ctx.full_name||'';
    await loadAll(false);
    refreshRoleNumbers();
    buildScreens();
    document.querySelectorAll('.bottomnav').forEach(function(nav){nav.innerHTML=bottomNavInner();});
    state.stack=['home'];showScreen('home');
    toast('أهلًا بك، '+ME);
    syncQueueNow(false);
    if(state.viewRole==='manager'&&COMPANY.setupCompleted===false){
      setTimeout(openFirstTimeSetup,200);
    }
    if(!resumeTourIfAny())getGPSOnce().then(updateGpsMarkers).catch(function(){});
  }else if(ctx&&ctx.status==='pending'){
    openSheet('حسابك بانتظار موافقة مدير شركتك','',
      '<div dir="rtl" class="card"><p class="para">وصل طلب انضمامك إلى مدير الشركة. حالة حسابك الآن: <b>في الانتظار</b>.<br>ستدخل التطبيق تلقائياً فور موافقة مديرك وتحديد دورك وقسمك.</p></div>'
      +'<button class="btn ghost" onclick="closeSheet();logout()">تسجيل الخروج</button>');
    state.stack=['login'];showScreen('login');
  }else if(session&&session.access_token){
    state.stack=['login'];showScreen('login');
    openPostAuthOnboardingSheet();
  }else{
    state.stack=['login'];showScreen('login');
  }
}
enterApp=function(){afterLogin();};
logout=async function(){
  stopGPSWatch();
  try{await authFetch('logout',null,'POST',session&&session.access_token);}catch(e){}
  clearSession();
  customers=[];plans=[];reps=[];MATERIALS=[];invoicesLog=[];notifications=[];
  state.stack=['login'];state.loginTab='data';
  document.querySelectorAll('.bottomnav').forEach(function(nav){nav.innerHTML=bottomNavInner();});
  showScreen('login');
  toast('سُجل خروجك');
};
savePassword=async function(){
  var cur=document.getElementById('pwCurrent'),nw=document.getElementById('pwNew'),cf=document.getElementById('pwConfirm');
  if(!nw||nw.value.length<6){toast('كلمة المرور الجديدة 6 أحرف فأكثر');return;}
  if(cf&&nw.value!==cf.value){toast('كلمتا المرور غير متطابقتين');return;}
  try{
    await authFetch('user',{password:nw.value},'PUT',session&&session.access_token);
    closeSheet();toast('غُيّرت كلمة مرور حسابك');
  }catch(e){toast('تعذّر تغيير كلمة المرور: '+e.message);}
};
/* ===== حفظ حقيقي: طابور مزامنة أولًا ثم تحديث محلي، ولا ادعاء عند الفشل ===== */
function nbUuidByName(name){
  var rows=DB.neighborhoods||[];
  for(var i=0;i<rows.length;i++)if(rows[i].name_ar===name)return rows[i].id;
  return null;
}
function repUuidByName(name){
  var r=reps.filter(function(x){return x.name===name;})[0];
  return r?r._uuid:null;
}
function afterSave(msg){
  state.syncQueue=syncTotalCount();
  if(msg)toast(msg+(navigator.onLine?'':' — محفوظ في طابور المزامنة'));
  syncQueueNow(false);
}
saveCustomer=function(force){
  if(!can('addCustomer')){denyPerm('addCustomer');return;}
  var data=readCustomerForm('add');
  if(!data.name){toast('أدخل اسم المحل');return;}
  if(!checkPhone('addPhone','رقم جوال المحل',true))return;
  var pos=state.addPos||null;
  var lat=pos?pos.lat:null,lon=pos?pos.lon:null;
  if(lat==null){var ctr=distCoord(data.district,secById(data.section));lat=ctr[0];lon=ctr[1];}
  if(!force){
    var dup=findDuplicate(data.name,lat,lon);
    if(dup){
      openSheet('محل قريب بهذا الاسم','',
        '<div class="card"><p class="para">يوجد محل قريب بهذا الاسم: <b>'+esc(dup.c.name)+'</b>، على بعد '+dup.d+' مترًا، أنشأه '+personRoleLabel(dup.c.createdBy)+' '+esc(dup.c.createdBy)+'. هل هو المحل نفسه؟</p></div>'
        +'<div class="menu-list"><button class="btn primary" onclick="linkToExisting('+dup.c.id+')">نعم، اربطني به وأنشئ حسابي الفرعي</button>'
        +'<button class="btn ghost" onclick="closeSheet();saveCustomer(true)">لا، محل مختلف</button></div>');
      return;
    }
  }
  var cid=luuid();
  var cat=catById(data.cat);
  enqueue('insert',{table:'customers',row:{id:cid,company_id:ctx.company_id,name:data.name,owner_name:data.owner||null,
    category_id:cat._uuid||null,main_phone:data.phone,neighborhood_id:nbUuidByName(data.district),
    street_address:data.street||null,lat:lat,lng:lon,location_accuracy_m:pos&&pos.acc?Math.round(pos.acc):null,
    location_source:pos?'gps':'manual',preferred_visit_weekday:WEEK_DAYS.indexOf(data.visitDay),
    preferred_delivery_type:{any:'any_time',range:'between'}[data.delivery]||data.delivery,notes:data.note||null,client_uuid:cid,created_by:ctx.profile_id}},'إضافة عميل '+data.name);
  enqueue('insert',{table:'customer_rep_accounts',row:{company_id:ctx.company_id,customer_id:cid,
    representative_id:ctx.profile_id,credit_ceiling:data.credit,created_by:ctx.profile_id}},'حساب فرعي '+data.name);
  (data.contacts||[]).forEach(function(p,i){
    var roleAlias={'صاحب المحل':'مالك المحل','مدير':'مدير المحل'};
    var roleRow=(DB.contactRoles||[]).filter(function(r){return r.name_ar===p.role||r.name_ar===roleAlias[p.role];})[0]
      ||(DB.contactRoles||[]).filter(function(r){return r.name_ar==='مالك المحل';})[0]||(DB.contactRoles||[])[0];
    enqueue('insert',{table:'customer_contacts',row:{company_id:ctx.company_id,customer_id:cid,
      contact_role_id:roleRow?roleRow.id:null,sort_order:i+1,full_name:p.name||data.owner||null,
      personal_phone:p.same?data.phone:(p.phone||null),same_as_main_phone:!!p.same,is_primary:i===0,created_by:ctx.profile_id}},'مسؤول محل '+data.name);
  });
  (data.pay||[]).forEach(function(m){
    enqueue('insert',{table:'customer_payment_methods',row:{company_id:ctx.company_id,customer_id:cid,method:m==='cheque'?'check':m}},'طريقة دفع '+data.name);
  });
  var c={id:nextCustomerId++,_uuid:cid,name:data.name,owner:data.owner||'—',district:data.district,section:data.section,
    cat:data.cat,_catUuid:cat._uuid,phone:data.phone,street:data.street,balance:0,credit:data.credit,lastDays:999,
    status:'waiting',lat:lat,lon:lon,code:'pending',ref:'',createdBy:ME,note:data.note,
    contacts:data.contacts,visitDay:data.visitDay,delivery:data.delivery,
    pay:data.pay&&data.pay.length?data.pay:['cash','transfer','credit'],
    repAccounts:[{rep:ME,_repUuid:ctx.profile_id,balance:0,credit:data.credit}],visits:[],
    debtDays:0,lastOrderDays:999,dormantReason:'',_ready:true};
  customers.unshift(c);
  state.customerId=c.id;
  afterSave(null);
  openSheet('حُفظ العميل',esc(c.name)+' — '+districtLabel(c.district),
    '<div class="card">'+kv('حالة كود الزيارة',codeBadge(c))+kv('المزامنة',navigator.onLine?'جارية الآن':'في طابور المزامنة على الجهاز')+'</div>'
    +'<div class="menu-list"><button class="btn primary" onclick="closeSheet();codeSheet('+c.id+')">تصدير ورقة الكود PDF</button>'
    +'<button class="btn ghost" onclick="closeSheet();openCustomer('+c.id+')">فتح ملف العميل</button></div>');
};
linkToExisting=function(id){
  var c=custById(id);ensureDetails(c);
  if(!c.repAccounts.some(function(a){return a.rep===ME;})){
    enqueue('insert',{table:'customer_rep_accounts',row:{company_id:ctx.company_id,customer_id:c._uuid,
      representative_id:ctx.profile_id,credit_ceiling:c.credit,created_by:ctx.profile_id}},'حساب فرعي '+c.name);
    c.repAccounts.push({rep:ME,_repUuid:ctx.profile_id,balance:0,credit:c.credit});
  }
  closeSheet();afterSave('رُبطت بالمحل وأُنشئ حسابك الفرعي فيه');
  openCustomer(id);
};
saveCustomerEdit=function(){
  if(!can('editCustomer')){denyPerm('editCustomer');return;}
  var c=custById(state.customerId);
  var data=readCustomerForm('edit');
  if(!data.name){toast('أدخل اسم المحل');return;}
  if(!checkPhone('editPhone','رقم جوال المحل',true))return;
  var cat=catById(data.cat);
  enqueue('patch',{table:'customers',filter:'id=eq.'+c._uuid,row:{name:data.name,owner_name:data.owner||null,
    category_id:cat._uuid||null,main_phone:data.phone,neighborhood_id:nbUuidByName(data.district),
    street_address:data.street||null,preferred_visit_weekday:WEEK_DAYS.indexOf(data.visitDay),
    preferred_delivery_type:{any:'any_time',range:'between'}[data.delivery]||data.delivery,notes:data.note||null,updated_by:ctx.profile_id}},'تعديل عميل '+data.name);
  Object.assign(c,data);
  afterSave('حُفظت تعديلات '+c.name);
  back();
};
deleteCustomerNow=function(id){
  var c=custById(id);
  enqueue('patch',{table:'customers',filter:'id=eq.'+c._uuid,row:{deleted_at:new Date().toISOString(),deleted_by:ctx.profile_id,is_active:false}},'حذف عميل '+c.name);
  customers=customers.filter(function(x){return x.id!==id;});
  closeSheet();afterSave('حُذف العميل');
  goRoot('customers');
};
saveSubAccount=function(id){
  var c=custById(id);
  var repName=document.getElementById('subRep').value;
  var credit=parseInt(document.getElementById('subCredit').value,10)||5000;
  enqueue('insert',{table:'customer_rep_accounts',row:{company_id:ctx.company_id,customer_id:c._uuid,
    representative_id:repUuidByName(repName),credit_ceiling:credit,created_by:ctx.profile_id}},'حساب فرعي '+c.name);
  c.repAccounts.push({rep:repName,_repUuid:repUuidByName(repName),balance:0,credit:credit});
  closeSheet();afterSave('أُنشئ الحساب الفرعي');renderProfile();
};
saveCategory=function(){
  var name=(document.getElementById('catName')||{}).value;
  if(name)name=name.trim();
  if(!name){toast('أدخل اسم التصنيف');return;}
  var color=(document.getElementById('catColor')||{}).value||'#0B3B4D';
  var id=luuid();
  enqueue('insert',{table:'customer_categories',row:{id:id,company_id:ctx.company_id,name_ar:name,color:color,
    sort_order:CATS.length+1,created_by:ctx.profile_id}},'تصنيف '+name);
  CATS.push({id:'cat-'+String(id).slice(0,8),_uuid:id,n:0,name:name,color:color,icon:'tag',active:true});
  closeSheet();afterSave('حُفظ التصنيف');renderCategories();
};
confirmDeleteCategory=function(id){
  var cat=catById(id);
  if(cat._uuid)enqueue('patch',{table:'customer_categories',filter:'id=eq.'+cat._uuid,row:{deleted_at:new Date().toISOString(),is_active:false}},'حذف تصنيف '+cat.name);
  CATS=CATS.filter(function(x){return x.id!==id;});
  closeSheet();afterSave('حُذف التصنيف');renderCategories();
};
function visitOutcomeCode(r){return {sold:'sold',noorder:'no_order',defer:'postponed',closed:'closed'}[r];}
saveVisit=function(){
  var c=custById(state.visitCustomerId);ensureDetails(c);
  var r=state.visitResult;
  if(!r){toast('اختر نتيجة الزيارة أولًا');return;}
  if(r!=='sold'&&state.visitReason<0){toast('اختر السبب أولًا');return;}
  if(!state.proof&&r!=='closed'){toast('امسح كود العميل أولًا لإثبات الحضور، أو اختر مسار استثناء من شاشة المسح');go('scan');return;}
  var labels={sold:'تم البيع',noorder:'لم يطلب',defer:'طلب تأجيل',closed:'محل مغلق'};
  var note=(document.getElementById('visitNote')||{}).value||'';
  var visitUuid=luuid();
  var reasonName=r==='noorder'&&NO_ORDER_REASONS[state.visitReason]?NO_ORDER_REASONS[state.visitReason][0]:null;
  var row={id:visitUuid,company_id:ctx.company_id,customer_id:c._uuid,representative_id:ctx.profile_id,
    tour_id:state.tourUuid||null,outcome_code:visitOutcomeCode(r),
    no_order_reason_id:reasonName&&(DB._reasonUuidByName||{})[reasonName]||null,
    postponed_to:r==='defer'?(document.getElementById('deferDate')||{}).value||null:null,
    closed_reason:r==='closed'&&CLOSED_REASONS[state.visitReason]?CLOSED_REASONS[state.visitReason][0]:null,
    note:note||reasonName||null,
    lat:realGPS?realGPS.lat:null,lng:realGPS?realGPS.lng:null,
    accuracy_m:realGPS?Math.round(realGPS.acc):null,
    visited_at:new Date().toISOString(),client_uuid:visitUuid,created_by:ctx.profile_id,
    proof_method:state.proof&&state.proof.indexOf('مسح الكود')===0?'qr_scan':state.proof&&state.proof.indexOf('رقم مرجعي')===0?'manual_reference':state.proof?'exception_approved':null,
    match_status:state.proofMatch||null,
    match_distance_m:state.proofDistance!=null?Math.round(state.proofDistance):null};
  if(r==='sold'){
    var total=roundMoney(visitTotal(c));
    var pay=document.getElementById('visitPay').value;
    if(pay==='credit'&&totalBalance(c)+total>c.credit){
      toast('هذه الفاتورة تتجاوز سقف دين العميل — السقف '+moneyText(c.credit)+' والرصيد بعدها '+moneyText(totalBalance(c)+total));
      return;
    }
    var seenMats={};
    for(var vi=0;vi<visitItems.length;vi++){
      var vit=visitItems[vi];
      if(vit.qty<=0){toast('كمية كل مادة أكبر من صفر');return;}
      var vk=vit.mat+'|'+(vit.unit||'');if(seenMats[vk]){toast('المادة مكررة بنفس الوحدة — اجمع كميتها في بند واحد');return;}
      seenMats[vk]=1;
    }
    enqueue('insert',{table:'visits',row:row},'زيارة '+c.name);
    var invUuid=luuid();
    enqueue('rpc',{name:'create_sale',onResult:'invoiceNumber',args:{p_customer:c._uuid,
      p_items:visitItems.map(function(it){var m=matById(it.mat);var u=unitOf(m,it.unit);return {item_id:m._uuid,item_unit_id:u._itemUnitUuid||null,quantity:it.qty,price_level:tierForCustomer(c)==='half'?'half_wholesale':tierForCustomer(c)};}),
      p_client_uuid:invUuid,p_payment_uuid:luuid(),p_method:(pay==='credit'||pay==='cheque')?null:pay,p_paid:null}},'فاتورة '+c.name);
    visitItems.forEach(function(it){var m=matById(it.mat);m.van=Math.max(0,m.van-it.qty*unitFactorFor(m,it.unit));});
    note=note||'فاتورة بقيمة '+moneyText(total)+' — '+payById(pay).name;
  }else{
    enqueue('insert',{table:'visits',row:row},'زيارة '+c.name);
    if(r==='noorder')note=note||reasonName;
    else if(r==='defer')note=note||DEFER_REASONS[state.visitReason][0];
    else note=note||CLOSED_REASONS[state.visitReason][0];
  }
  c.visits.unshift({result:labels[r],when:gregDate(0),by:ME,proof:state.proof||'بلا إثبات',note:note});
  c.status=r==='sold'||r==='noorder'?'done':r==='defer'?'waiting':'closed';
  c.lastDays=0;
  visitItems=null;state.proof=null;state.proofMatch=null;state.proofDistance=null;
  afterSave('سُجلت الزيارة: '+labels[r]+' — '+c.name);
  back();back();
};
openInvoice=function(){
  if(!state.invCustomerId&&customers.length)state.invCustomerId=customers[0].id;
  go('invoice');
};
saveInvoice=function(){
  var c=state.invType==='customer'?custById(state.invCustomerId):null;
  var total=invTotal();
  if(total<=0){toast('أضف بندًا واحدًا على الأقل بكمية أكبر من صفر');return;}
  if(state.invType!=='customer'){
    toast('الفاتورة النقدية بلا عميل والحساب العام يحتاجان عميلًا مسجلًا في القاعدة — اختر عميلًا أو أنشئ حسابًا عامًا من العملاء');
    return;
  }
  var paid=parseFloat((document.getElementById('invPaid')||{}).value)||0;
  var seenInv={};
  for(var ii=0;ii<state.invItems.length;ii++){
    var iit=state.invItems[ii];
    if(iit.qty<=0){toast('كمية كل بند أكبر من صفر');return;}
    var ik=iit.mat+'|'+(iit.unit||'');if(seenInv[ik]){toast('المادة مكررة بنفس الوحدة — اجمع كميتها في بند واحد');return;}
    seenInv[ik]=1;
  }
  if(c&&state.invPay==='credit'&&totalBalance(c)+(total-paid)>c.credit){
    toast('هذه الفاتورة تتجاوز سقف دين العميل — السقف '+moneyText(c.credit)+' والرصيد بعدها '+moneyText(totalBalance(c)+(total-paid)));
    return;
  }
  enqueue('rpc',{name:'create_sale',onResult:'invoiceNumber',args:{p_customer:c._uuid,
    p_items:state.invItems.map(function(it){var m=matById(it.mat);var u=unitOf(m,it.unit);return {item_id:m._uuid,item_unit_id:u._itemUnitUuid||null,quantity:it.qty,price_level:tierForCustomer(c)==='half'?'half_wholesale':tierForCustomer(c)};}),
    p_client_uuid:luuid(),p_payment_uuid:luuid(),p_method:(state.invPay==='credit'||state.invPay==='cheque'||paid<=0)?null:state.invPay,p_paid:paid}},'فاتورة '+c.name);
  state.invItems.forEach(function(it){var m=matById(it.mat);m.van=Math.max(0,m.van-it.qty*unitFactorFor(m,it.unit));});
  var itemsCopy=state.invItems.slice();
  state.invItems=null;
  afterSave(null);
  openSheet('الفاتورة بانتظار تأكيد الخادم',esc(c.name),
    '<div class="card">'+kv('الإجمالي',money(total))+kv('المدفوع',money(paid))+kv('المتبقي',money(total-paid))
    +kv('طريقة الدفع',payById(state.invPay).name)
    +kv('رقم الفاتورة',state.lastInvoiceNumber?'<span class="ltr">'+state.lastInvoiceNumber+'</span>':'يُمنح من الخادم عند المزامنة')+'</div>'
    +'<div class="menu-list"><button class="btn primary" onclick="closeSheet();go(\'invoices\')">المبيعات والفواتير</button>'
    +'<button class="btn ghost" onclick="closeSheet();back()">رجوع</button></div>');
};
saveCollect=function(no){
  var inv=invByNo(no);
  var amount=parseFloat((document.getElementById('collectAmount')||{}).value)||0;
  var method=(document.getElementById('collectMethod')||{}).value||'cash';
  if(!inv||amount<=0){toast('أدخل مبلغ القبض');return;}
  if(method==='cheque'){toast('سجّل الشيك من شاشة الشيكات، ويُخصم عند تحصيله');return;}
  enqueue('rpc',{name:'record_payment',onResult:'receiptNumber',args:{p_customer:inv._customerUuid,
    p_amount:amount,p_method:method==='cheque'?'check':method,p_client_uuid:luuid(),p_invoice_id:inv._uuid||null}},'قبض '+inv.who);
  inv.paid=(inv.paid||0)+amount;
  inv.payments=inv.payments||[];
  inv.payments.push({amount:amount,method:method,when:'اليوم',by:ME});
  closeSheet();afterSave('سُجل قبض '+moneyText(amount)+' من '+inv.who+' — رقم السند من الخادم عند المزامنة');
  renderScreen(state.screen);
};
doCancelInvoice=function(no){
  var inv=invByNo(no);
  var reason=(document.getElementById('cancelReason')||{}).value||'';
  if(inv&&inv._uuid)enqueue('rpc',{name:'cancel_invoice',args:{p_invoice:inv._uuid,p_reason:reason||null}},'إلغاء فاتورة '+no);
  if(inv){inv.status='cancelled';inv.cancelledBy=ME;inv.cancelReason=reason;}
  closeSheet();afterSave('أُرسل إلغاء الفاتورة '+fmt(no)+' — بانتظار تأكيد الخادم');
  renderScreen(state.screen);
};
saveReturnFromInvoice=function(no){
  var inv=invByNo(no);
  var qty=parseFloat((document.getElementById('retInvQty')||{}).value)||0;
  if(!inv||qty<=0){toast('أدخل كمية المرتجع');return;}
  var m=matById((document.getElementById('retInvMat')||{}).value);
  var docId=luuid();
  if(m)enqueue('rpc',{name:'create_customer_return',args:{p_customer:inv._customerUuid,p_invoice:inv._uuid,
    p_items:[{item_id:m._uuid,quantity:qty,unit_price:m.half,condition:'good'}],p_note:'مرتجع من فاتورة',p_client_uuid:docId}},'مرتجع '+inv.who);
  closeSheet();afterSave('أُرسل مرتجع '+inv.who+' — بانتظار تأكيد الخادم');
  renderScreen(state.screen);
};
function ensureUnitRow(name){
  var row=(DB.units||[]).filter(function(u){return u.name_ar===name;})[0];
  if(!row){
    var id=luuid();
    enqueue('insert',{table:'units_of_measure',row:{id:id,company_id:ctx.company_id,name_ar:name}},'وحدة '+name);
    row={id:id,name_ar:name};DB.units=DB.units||[];DB.units.push(row);
  }
  return row;
}
saveMaterial=function(){
  var name=document.getElementById('matName').value.trim();
  if(!name){toast('أدخل اسم المادة');return;}
  function num(id){var el=document.getElementById(id);return el?parseFloat(el.value)||0:0;}
  var unit=document.getElementById('matUnit').value;
  var subUnit=document.getElementById('matSubUnit').value;
  var factor=parseFloat(document.getElementById('matFactor').value);
  if(!factor||factor<=0){toast('أدخل معامل التحويل بنفسك: كم '+subUnit+' تساوي '+unit);return;}
  if(unit===subUnit&&factor!==1){toast('الوحدة الرئيسية والفرعية مختلفتان أو المعامل 1');return;}
  /* وحدات البيع: الرئيسية بمعاملها، الفرعية أساسية بمعامل 1، وإضافية اختيارية
     (طرد/علبة) بمعاملها، ولكل وحدة أسعارها المكررة الخاصة بها */
  var saleUnits=[
    {name:unit,factor:factor,isDefault:true,
     wholesale:num('matWholesale'),half:num('matHalf'),consumer:num('matConsumer')}
  ];
  if(subUnit!==unit)saleUnits.push({name:subUnit,factor:1,isDefault:false,
    wholesale:num('matSubWholesale'),half:num('matSubHalf'),consumer:num('matSubConsumer')});
  var unit3El=document.getElementById('matUnit3');
  var unit3=unit3El?unit3El.value:'';
  if(unit3&&unit3!==unit&&unit3!==subUnit){
    var f3=parseFloat((document.getElementById('matFactor3')||{}).value)||0;
    if(f3<=0){toast('أدخل معامل تحويل الوحدة الإضافية: كم '+subUnit+' تساوي');return;}
    saleUnits.push({name:unit3,factor:f3,isDefault:false,
      wholesale:num('mat3Wholesale'),half:num('mat3Half'),consumer:num('mat3Consumer')});
  }
  var data={name:name,code:document.getElementById('matCode').value.trim(),
    cat:document.getElementById('matCat').value,unit:unit,subUnit:subUnit,factor:factor,
    buy:num('matBuy'),wholesale:saleUnits[0].wholesale,half:saleUnits[0].half,consumer:saleUnits[0].consumer};
  var subRow=ensureUnitRow(subUnit);
  var catRow=(DB.itemCats||[]).filter(function(c){return c.name_ar===data.cat;})[0];
  var editing=state.matEditId?matById(state.matEditId):null;
  var itemId=editing&&editing._uuid?editing._uuid:luuid();
  if(editing&&editing._uuid){
    enqueue('patch',{table:'items',filter:'id=eq.'+itemId,row:{name_ar:data.name,barcode:data.code||null,
      item_category_id:catRow?catRow.id:null,base_unit_id:subRow.id,
      wholesale_price:data.wholesale,half_wholesale_price:data.half,consumer_price:data.consumer,
      updated_by:ctx.profile_id}},'تعديل مادة '+data.name);
  }else{
    enqueue('insert',{table:'items',row:{id:itemId,company_id:ctx.company_id,name_ar:data.name,
      item_category_id:catRow?catRow.id:null,barcode:data.code||null,
      base_unit_id:subRow.id,wholesale_price:data.wholesale,
      half_wholesale_price:data.half,consumer_price:data.consumer,created_by:ctx.profile_id}},'مادة '+data.name);
  }
  /* كل وحدة بيع تحفظ بمعامل تحويلها وأسعارها، ولا تضيع عند إعادة الفتح */
  var localUnits=saleUnits.map(function(u){
    var urow=ensureUnitRow(u.name);
    var existing=(DB.itemUnits||[]).filter(function(x){return x.item_id===itemId&&x.unit_id===urow.id;})[0];
    var iuId=existing?existing.id:luuid();
    enqueue('upsert',{table:'item_units',onConflict:'item_id,unit_id',row:{id:iuId,company_id:ctx.company_id,
      item_id:itemId,unit_id:urow.id,conversion_factor:u.factor,is_default_sale_unit:u.isDefault,is_active:true,
      wholesale_price:u.wholesale,half_wholesale_price:u.half,consumer_price:u.consumer}},
      'وحدة '+u.name+' لمادة '+data.name);
    var rec={id:iuId,item_id:itemId,unit_id:urow.id,conversion_factor:u.factor,is_default_sale_unit:u.isDefault,
      wholesale_price:u.wholesale,half_wholesale_price:u.half,consumer_price:u.consumer};
    DB.itemUnits=(DB.itemUnits||[]).filter(function(x){return !(x.item_id===itemId&&x.unit_id===urow.id);});
    DB.itemUnits.push(rec);
    return {name:u.name,factor:u.factor,_itemUnitUuid:iuId,_unitUuid:urow.id,
      wholesale:u.wholesale,half:u.half,consumer:u.consumer};
  });
  if(state.viewRole==='manager'&&data.buy>0){
    enqueue('upsert',{table:'item_costs',onConflict:'item_id',row:{item_id:itemId,company_id:ctx.company_id,
      purchase_price:data.buy,updated_by:ctx.profile_id}},'سعر شراء '+data.name);
  }
  if(editing&&editing._uuid)Object.assign(editing,data,{units:localUnits,
    _unitUuid:localUnits[0]._unitUuid,_itemUnitUuid:localUnits[0]._itemUnitUuid});
  else MATERIALS.push(Object.assign({id:'m'+(MATERIALS.length+1),_uuid:itemId,active:true,van:0,warehouse:0,
    units:localUnits,_unitUuid:localUnits[0]._unitUuid,_itemUnitUuid:localUnits[0]._itemUnitUuid},data));
  afterSave('حُفظت المادة — '+unit+' تساوي '+fmt(factor)+' '+subUnit);back();
};
/* أسعار الوحدة الفرعية والإضافية تضاف لشاشة المادة المعتمدة */
(function(){
  if(typeof renderMaterialForm!=='function')return;
  var _rmf=renderMaterialForm;
  renderMaterialForm=function(){
    _rmf();
    var body=document.getElementById('materialFormBody');if(!body)return;
    var btn=body.querySelector('button.btn.primary');if(!btn)return;
    var m=state.matEditId?matById(state.matEditId):null;
    var us=m?matUnits(m):[];
    var sub=us.filter(function(u){return u.factor===1;})[0]||{};
    var extra=us.filter(function(u){return m&&u.name!==m.unit&&u.name!==m.subUnit;})[0]||{};
    var div=document.createElement('div');
    div.innerHTML='<div class="sec-title">أسعار الوحدة الفرعية</div><div class="card">'
      +field('سعر جملة الفرعية','<input class="input" id="matSubWholesale" inputmode="numeric" value="'+(sub.wholesale||'')+'">')
      +field('سعر نصف جملة الفرعية','<input class="input" id="matSubHalf" inputmode="numeric" value="'+(sub.half||'')+'">')
      +field('سعر مستهلك الفرعية','<input class="input" id="matSubConsumer" inputmode="numeric" value="'+(sub.consumer||'')+'">')
      +'</div><div class="sec-title">وحدة بيع إضافية (طرد/علبة)</div><div class="card">'
      +field('الوحدة الإضافية',sel('matUnit3',[['','بلا وحدة إضافية']].concat(UNITS),extra.name||''))
      +field('تساوي كم وحدة فرعية','<input class="input" id="matFactor3" inputmode="numeric" value="'+(extra.factor||'')+'" placeholder="أدخل الرقم بنفسك">')
      +field('سعر جملة الإضافية','<input class="input" id="mat3Wholesale" inputmode="numeric" value="'+(extra.wholesale||'')+'">')
      +field('سعر نصف جملة الإضافية','<input class="input" id="mat3Half" inputmode="numeric" value="'+(extra.half||'')+'">')
      +field('سعر مستهلك الإضافية','<input class="input" id="mat3Consumer" inputmode="numeric" value="'+(extra.consumer||'')+'">')
      +'</div>';
    body.insertBefore(div,btn);
  };
})();
toggleMaterialActive=function(id){
  var m=matById(id);
  m.active=!m.active;
  if(m._uuid)enqueue('patch',{table:'items',filter:'id=eq.'+m._uuid,row:{is_active:m.active,updated_by:ctx.profile_id}},(m.active?'تفعيل مادة ':'إيقاف مادة ')+m.name);
  closeSheet();afterSave(m.active?'فُعّلت المادة':'أُوقفت المادة');renderMaterials();
};
savePlan=function(){
  var name=document.getElementById('planName').value.trim();
  if(!name){toast('أدخل اسم الخطة');return;}
  var sec=document.getElementById('planSection').value;
  var dists=[].slice.call(document.querySelectorAll('.plan-dist-switch.on')).map(function(el){return el.getAttribute('data-district');});
  if(!dists.length){
    dists=[].slice.call(document.querySelectorAll('#planDistricts input:checked')).map(function(el){return el.value;});
  }
  if(!dists.length){toast('اختر حيًا واحدًا على الأقل للخطة');return;}
  var dayName=document.getElementById('planDay').value;
  var repName=document.getElementById('planRep').value;
  var planId=luuid();
  var secRow=SECTIONS.filter(function(s){return s.id===sec;})[0];
  enqueue('insert',{table:'distribution_plans',row:{id:planId,company_id:ctx.company_id,name:name,
    representative_id:repUuidByName(repName),section_id:secRow?secRow._uuid:null,
    weekday:WEEK_DAYS.indexOf(dayName),status:'approved',created_by:ctx.profile_id}},'خطة '+name);
  dists.forEach(function(d,i){
    var nb=nbUuidByName(d);
    if(nb)enqueue('insert',{table:'plan_neighborhoods',row:{company_id:ctx.company_id,plan_id:planId,
      neighborhood_id:nb,sort_order:i+1}},'حي خطة '+d);
    customers.filter(function(c){return c.district===d;}).forEach(function(c,j){
      enqueue('insert',{table:'plan_customers',row:{company_id:ctx.company_id,plan_id:planId,
        customer_id:c._uuid,sort_order:(j+1)*10,added_by:ctx.profile_id}},'عميل خطة '+c.name);
    });
  });
  var custCount=customers.filter(function(c){return dists.indexOf(c.district)>-1;}).length;
  plans.unshift({id:plans.length+1,_uuid:planId,name:name,day:dayName,rep:repName,section:sec,
    districts:dists,customers:custCount,done:0,status:'مجدولة'});
  closeSheet();afterSave('حُفظت الخطة الأسبوعية');renderPlans();
};
saveException=function(){
  var date=document.getElementById('exDate').value;
  var repName=document.getElementById('exRep').value;
  var reason=document.getElementById('exReason').value;
  var note=document.getElementById('exNote').value||'';
  enqueue('insert',{table:'plan_exceptions',row:{company_id:ctx.company_id,
    representative_id:repName&&repName!=='كل المندوبين'?repUuidByName(repName):null,
    exception_date:date,exception_type:'skip_day',reason:reason+(note?' — '+note:''),created_by:ctx.profile_id}},'استثناء خطة');
  planExceptions.unshift({id:planExceptions.length+1,date:date,rep:repName,reason:reason,note:note||'—'});
  closeSheet();afterSave('حُفظ استثناء العطلة');renderPlans();
};
saveExpense=function(){
  var title=(document.getElementById('expTitle')||{}).value||'';
  var amount=parseFloat((document.getElementById('expAmount')||{}).value)||0;
  if(!title.trim()||amount<=0){toast('أدخل عنوان المصروف ومبلغه');return;}
  var cat=(document.getElementById('expCat')||{}).value||'أخرى';
  var method=(document.getElementById('expMethod')||{}).value||'cash';
  var catRow=(DB.expenseCats||[]).filter(function(c){return c.name_ar===cat;})[0];
  var id=luuid();
  var expStatus=state.viewRole==='manager'?'approved':'pending';
  enqueue('insert',{table:'expenses',row:{id:id,company_id:ctx.company_id,category_id:catRow?catRow.id:null,
    created_by:ctx.profile_id,amount:amount,expense_date:datePlus(0),description:title.trim(),
    status:expStatus,payment_method:method==='cheque'?'check':method,client_uuid:id}},'مصروف '+title.trim());
  expensesLog.unshift({id:expensesLog.length+1,_uuid:id,title:title.trim(),cat:cat,amount:amount,
    method:method,when:'اليوم',by:ME});
  closeSheet();afterSave('سُجل المصروف: '+title.trim()+' — '+moneyText(amount));renderFin();
};
deleteExpense=function(id){
  var e=expensesLog.filter(function(x){return x.id===id;})[0];
  if(e&&e._uuid)enqueue('patch',{table:'expenses',filter:'id=eq.'+e._uuid,row:{deleted_at:new Date().toISOString()}},'حذف مصروف');
  expensesLog=expensesLog.filter(function(x){return x.id!==id;});
  closeSheet();afterSave('حُذف المصروف');renderFin();
};
saveCheque=function(){
  var c=custById(parseInt(document.getElementById('chCustomer').value,10));
  var amount=parseInt(document.getElementById('chAmount').value,10)||0;
  if(!c._uuid||amount<=0){toast('اختر العميل وأدخل مبلغ الشيك');return;}
  var bank=document.getElementById('chBank').value||'—';
  var due=document.getElementById('chDue').value||datePlus(14);
  var id=luuid();
  enqueue('insert',{table:'cheques',row:{id:id,company_id:ctx.company_id,customer_id:c._uuid,
    received_by:ctx.profile_id,bank_name:bank,amount:amount,due_date:due,status:'received',client_uuid:id}},'شيك '+c.name);
  cheques.unshift({id:cheques.length+1,_uuid:id,customer:c.name,bank:bank,amount:amount,due:due,
    status:'مستلم',invoiceNo:null,rep:ME});
  closeSheet();afterSave('حُفظ الشيك المستلم من '+c.name);refreshFinOrStock();
};
collectCheque=function(id){
  var ch=cheques.filter(function(x){return x.id===id;})[0];
  if(ch&&ch._uuid)enqueue('rpc',{name:'update_cheque_status',args:{p_cheque:ch._uuid,p_status:'cleared'}},'تحصيل شيك '+ch.customer);
  if(ch)ch.status='محصّل';
  afterSave('حُصّل شيك '+(ch?ch.customer:''));refreshFinOrStock();
};
bounceCheque=function(id){
  var ch=cheques.filter(function(x){return x.id===id;})[0];
  if(ch&&ch._uuid)enqueue('rpc',{name:'update_cheque_status',args:{p_cheque:ch._uuid,p_status:'bounced'}},'شيك مرتجع '+ch.customer);
  if(ch)ch.status='مرتجع';
  afterSave('سُجل شيك '+(ch?ch.customer:'')+' مرتجعًا — تابع التحصيل مع العميل');refreshFinOrStock();
};
function vehicleForRepName(name){
  var uuid=repUuidByName(name);
  return uuid?(DB._vehicleByRep||{})[uuid]:null;
}
saveLoad=function(){
  var van=document.getElementById('loadVan').value;
  var m=matById(document.getElementById('loadMat').value);
  var qty=parseInt(document.getElementById('loadQty').value,10)||0;
  if(qty<=0){toast('أدخل كمية التحميل');return;}
  var veh=vehicleForRepName(van);
  var wh=(DB.warehouses||[])[0];
  if(!veh){toast('لا سيارة مسجلة لهذا المندوب في القاعدة — سجّل سيارته أولًا من إدارة الشركة');return;}
  enqueue('insert',{table:'inventory_movements',row:{company_id:ctx.company_id,item_id:m._uuid,
    location_type:'vehicle',vehicle_id:veh.id,warehouse_id:null,movement_type:'loading_in',
    quantity:qty*(m.factor||1),unit_id:m._unitUuid||null,created_by:ctx.profile_id,client_uuid:luuid()}},'تحميل '+m.name);
  enqueue('insert',{table:'inventory_movements',row:{company_id:ctx.company_id,item_id:m._uuid,
    location_type:'warehouse',warehouse_id:wh?wh.id:null,movement_type:'loading_out',
    quantity:-qty*(m.factor||1),unit_id:m._unitUuid||null,created_by:ctx.profile_id,client_uuid:luuid()}},'إخراج مستودع '+m.name);
  addToVan(van,m.id,qty*(m.factor||1));
  m.warehouse=Math.max(0,m.warehouse-qty*(m.factor||1));
  vanLoads.unshift({id:vanLoads.length+1,mat:m.id,qty:qty,when:'اليوم',by:ME,rep:van});
  afterSave('حُمّل '+fmt(qty)+' '+m.unit+' من '+m.name+' على سيارة '+van);renderStock();
};
saveCount=function(rep){
  var veh=vehicleForRepName(rep);
  var countId=luuid();
  enqueue('insert',{table:'inventory_counts',row:{id:countId,company_id:ctx.company_id,
    location_type:'vehicle',vehicle_id:veh?veh.id:null,counted_by:ctx.profile_id,
    status:'submitted',counted_at:new Date().toISOString(),client_uuid:countId}},'جرد سيارة '+rep);
  var diffs=[];
  MATERIALS.forEach(function(m){
    var el=document.getElementById('count-'+m.id);
    if(!el)return;
    var counted=parseInt(el.value,10)||0;
    var system=vanQty(rep,m.id);
    enqueue('insert',{table:'inventory_count_items',row:{company_id:ctx.company_id,
      inventory_count_id:countId,item_id:m._uuid,system_quantity:system,counted_quantity:counted,
}},'بند جرد '+m.name);
    if(counted!==system)diffs.push(m.name+': مسجل '+fmt(system)+' ومعدود '+fmt(counted));
    if(rep===ME)m.van=counted;
    else{VAN_STOCK[rep]=VAN_STOCK[rep]||{};VAN_STOCK[rep][m.id]=counted;}
  });
  var box=document.getElementById('countResult');
  if(box)box.innerHTML='<div class="card"><h3>نتيجة مطابقة جرد سيارة '+esc(rep)+'</h3>'
    +(diffs.length?diffs.map(function(d){return kv('فرق',esc(d));}).join(''):kv('الجرد',badge('مطابق','green')))+'</div>';
  afterSave('حُفظ جرد سيارة '+rep+(diffs.length?' بفروق معلنة':' مطابقًا'));
};
saveOrder=function(){
  var rep=state.viewRole==='rep'?ME:document.getElementById('orderRep').value;
  var m=matById(document.getElementById('orderMat').value);
  var qty=parseInt(document.getElementById('orderQty').value,10)||0;
  if(qty<=0){toast('أدخل كمية الطلبية');return;}
  var veh=vehicleForRepName(rep);
  var wh=(DB.warehouses||[])[0];
  var repUuid=repUuidByName(rep);
  if(!repUuid||!veh||!wh){toast('لا يمكن إرسال الطلبية: المندوب أو سيارته أو المستودع غير محدد — راجع المدير');return;}
  var orderId=luuid();
  enqueue('rpc',{name:'create_loading_order',args:{
    p_order:{id:orderId,company_id:ctx.company_id,representative_id:repUuid,
      vehicle_id:veh.id,warehouse_id:wh.id,status:'requested',client_uuid:orderId},
    p_items:[{company_id:ctx.company_id,loading_order_id:orderId,item_id:m._uuid,
      unit_id:m._unitUuid||null,requested_quantity:qty}]}},'طلبية تحميل '+rep);
  loadOrders.unshift({id:loadOrders.length+1,_uuid:orderId,rep:rep,mat:m.id,qty:qty,
    status:'بانتظار التحميل',when:'اليوم',by:ME});
  afterSave('أُرسلت طلبية التحميل');renderStock();
};
approveOrder=function(id){
  var o=loadOrders.filter(function(x){return x.id===id;})[0];
  if(o&&o._uuid)enqueue('rpc',{name:'approve_loading_order',args:{p_order:o._uuid}},'اعتماد طلبية '+o.rep);
  if(o){var m=matById(o.mat);o.status='حُمّلت';addToVan(o.rep,o.mat,o.qty*(m?m.factor||1:1));}
  afterSave('حُمّلت طلبية '+(o?o.rep:''));renderStock();
};
rejectOrder=function(id){
  var o=loadOrders.filter(function(x){return x.id===id;})[0];
  if(o&&o._uuid)enqueue('patch',{table:'loading_orders',filter:'id=eq.'+o._uuid,row:{status:'rejected'}},'رفض طلبية '+o.rep);
  if(o)o.status='مرفوضة';
  afterSave('رُفضت طلبية '+(o?o.rep:''));renderStock();
};
cancelOrder=function(id){
  var o=loadOrders.filter(function(x){return x.id===id;})[0];
  if(o&&o._uuid)enqueue('patch',{table:'loading_orders',filter:'id=eq.'+o._uuid,row:{status:'cancelled'}},'إلغاء طلبية');
  if(o)o.status='ملغاة';
  afterSave('أُلغيت طلبيتك');renderStock();
};
saveReturn=function(){
  var c=custById(parseInt(document.getElementById('retCustomer').value,10));
  var m=matById(document.getElementById('retMat').value);
  var qty=parseFloat(document.getElementById('retQty').value)||0;
  if(!c._uuid||qty<=0){toast('اختر العميل وأدخل كمية المرتجع');return;}
  var reason=document.getElementById('retReason').value;
  var linkedNo=parseInt(document.getElementById('retInvoice').value,10)||null;
  var linked=linkedNo?invByNo(linkedNo):null;
  var docId=luuid();
  enqueue('rpc',{name:'create_customer_return',args:{p_customer:c._uuid,p_invoice:linked?linked._uuid:null,
    p_items:[{item_id:m._uuid,quantity:qty,unit_price:m.half,condition:'good'}],p_note:reason,p_client_uuid:docId}},'مرتجع '+c.name);
  returnsLog.unshift({id:returnsLog.length+1,_uuid:docId,customer:c.name,mat:m.id,qty:qty,reason:reason,
    when:'اليوم',invoiceNo:linkedNo,value:qty*m.half,rep:ME});
  afterSave('سُجل مرتجع '+c.name);refreshFinOrStock();
};
/* ===== الجولة والتتبع الحقيقي ===== */
startTourHere=function(fromPlan){
  var district=state.district;
  var sec=sectionOfDistrict(district);
  var me=reps.filter(function(r){return r.name===ME;})[0];
  if(state.viewRole==='rep'&&ctx&&ctx.section_id){
    var myKey=(DB._secKey||{})[ctx.section_id];
    if(myKey&&sec.id!==myKey){
      openSheet('خارج قسمك المخصص','',
        '<div class="card"><p class="para">أنت مخصص ل'+secById(myKey).name+'، ولا يمكن بدء جولة في '+sec.name+'.</p></div>'
        +'<button class="btn primary" onclick="closeSheet()">فهمت</button>');
      return;
    }
  }
  if(state.viewRole==='rep'&&me&&me.tourMode==='plan'&&!fromPlan){
    openSheet('جولة بخطة مرسومة','',
      '<div class="card"><p class="para">وضع جولتك: خطة مرسومة فقط. ابدأ من خطة اليوم في خطط التوزيع.</p></div>'
      +'<button class="btn primary" onclick="closeSheet();go(\'plans\')">فتح خطط التوزيع</button>');
    return;
  }
  state.tourDistrict=district;
  state.tourTab='tour';
  state.tourOn=true;state.tourPaused=false;
  state.tourQueue=districtCustomers(district).map(function(c){return c.id;});
  state.tourUuid=luuid();
  var plan=myPlanToday();
  enqueue('insert',{table:'tours',row:{id:state.tourUuid,company_id:ctx.company_id,
    representative_id:ctx.profile_id,plan_id:plan?plan._uuid:null,
    section_id:sec?sec._uuid:null,status:'running',started_at:new Date().toISOString(),
    start_lat:realGPS?realGPS.lat:null,start_lng:realGPS?realGPS.lng:null,
    client_uuid:state.tourUuid}},'بدء جولة '+district);
  trackState.points=0;trackState.lastAt=0;trackState.lastSent=null;trackState.lastError=null;
  lstore('captain-tour',{uuid:state.tourUuid,district:district,startedAt:Date.now(),points:0,lastAt:0});
  go('tour');
  startGPSWatch(onTrackPoint).then(function(ok){
    if(ok){getGPSOnce().then(onTrackPoint).catch(function(e){toast(e.message);});}
    else toast(trackState.lastError||'التتبع لم يبدأ — تحقق من إذن الموقع');
    refreshTrackingStatus();
  });
  afterSave('بدأت الجولة في '+districtLabel(district));
};
toggleTour=function(){
  state.tourPaused=!state.tourPaused;
  if(state.tourPaused)stopGPSWatch();
  else{trackState.lastSent=null;startGPSWatch(onTrackPoint).then(function(){refreshTrackingStatus();});}
  if(state.tourUuid)enqueue('patch',{table:'tours',filter:'id=eq.'+state.tourUuid,
    row:{status:state.tourPaused?'paused':'running'}},state.tourPaused?'إيقاف جولة مؤقتًا':'استكمال جولة');
  renderTour();refreshTrackingStatus();
  if(state.screen==='map')renderMap();
  afterSave(state.tourPaused?'أُوقفت الجولة مؤقتًا — التتبع متوقف':'استُكملت الجولة — التتبع يعمل');
};
confirmEndTour=function(){
  state.tourOn=false;state.tourPaused=false;
  stopGPSWatch();
  if(state.tourUuid)enqueue('patch',{table:'tours',filter:'id=eq.'+state.tourUuid,
    row:{status:'finished',ended_at:new Date().toISOString(),
      end_lat:realGPS?realGPS.lat:null,end_lng:realGPS?realGPS.lng:null}},'إنهاء جولة');
  state.tourUuid=null;
  lstore('captain-tour',null);
  closeSheet();renderTour();
  if(state.screen==='map')renderMap();
  afterSave('انتهت الجولة — ملخصها في التقارير');
};
/* ===== مسح كود إثبات الزيارة: تحقق خادمي + مطابقة موقع حقيقية ===== */
var issuedCodes={}; /* كود صادر الآن في الذاكرة فقط، لا يُحفظ على الجهاز */
renderScan=function(){
  var c=custById(state.visitCustomerId);
  var dist=realGPS&&c.lat?haversineM(realGPS.lat,realGPS.lng,c.lat,c.lon):null;
  document.getElementById('scanBody').innerHTML=
    '<div class="scan-frame"><div class="scan-box">'+ic('qr',72)+'</div>'
    +'<div class="scan-shop"><div class="t">'+esc(c.name)+'</div><div class="s">'+districtLabel(c.district)+' — وجّه الكاميرا إلى كود المحل أو أدخل الكود المطبوع</div></div></div>'
    +'<div class="card">'+kv('حالة كود المحل',codeBadge(c))
    +kv('موقعك الآن',realGPS?('دقة GPS: '+fmt(Math.round(realGPS.acc))+' م'+(dist!=null?' — المسافة عن المحل '+fmt(dist)+' م':'')):'جارٍ تحديد الموقع…')
    +(state.viewRole!=='rep'?kv('الرقم المرجعي المطبوع','<span class="ltr">'+esc(c.ref||'—')+'</span>'):'')+'</div>'
    +field('كود الزيارة المطبوع','<input class="input ltr" id="scanCodeInput" placeholder="XXXX-XXXX" autocomplete="off">')
    +'<button class="btn amber" onclick="scanCode()">'+ic('qr',20)+' التحقق من الكود</button>'
    +'<button class="btn ghost" onclick="retryLocation()">إعادة التقاط الموقع</button>'
    +'<div class="sec-title">تعذر المسح؟</div>'
    +field('الرقم المرجعي يدويًا','<input class="input ltr" id="manualRef" placeholder="الرقم المرجعي تحت الكود">')
    +'<button class="btn ghost" onclick="manualRefSubmit()">التحقق بالرقم المرجعي</button>'
    +'<div class="sec-title">مسارات الاستثناء</div><div class="menu-list">'
    +'<button class="btn ghost" onclick="scanException(\'pending\')">الكود لم يصل بعد</button>'
    +'<button class="btn ghost" onclick="scanException(\'damaged\')">الورقة مفقودة أو تالفة</button>'
    +'<button class="btn ghost" onclick="scanException(\'approved\')">زيارة بلا مسح بموافقة مشرف</button>'
    +'<button class="btn ghost" onclick="scanException(\'closed\')">المحل مغلق — بلا مسح</button>'
    +'</div>'+signHtml(false);
  if(!realGPS)getGPSOnce().then(function(){if(state.screen==='scan')renderScan();}).catch(function(){});
};
function proofDistance(c){
  if(!realGPS||!c.lat)return null;
  return haversineM(realGPS.lat,realGPS.lng,c.lat,c.lon);
}
function acceptVerifiedProof(c,methodLabel){
  var d=proofDistance(c);
  var match=d==null?'no_signal':d<=50?'matched':d<=150?'near':'far';
  state.proofDistance=d;
  state.proofMatch=match;
  if(match==='far'){
    openSheet('نتيجة المطابقة: بعيد',esc(c.name),
      '<div class="card">'+kv('المسافة عن المحل',fmt(d)+' مترًا')
      +'<p class="para mt8">موقعك بعيد عن المحل — أعد التقاط الموقع أو تابع بسبب مكتوب يظهر في التقارير.</p></div>'
      +field('سبب المتابعة','<input class="input" id="farReason" placeholder="مثال: إشارة ضعيفة داخل السوق">')
      +'<div class="menu-list"><button class="btn primary" onclick="retryLocation()">إعادة التقاط الموقع</button>'
      +'<button class="btn amber" onclick="closeSheet();acceptProof(\'مسح الكود — بعيد ('+d+' مترًا)\')">المتابعة بسبب مكتوب</button></div>');
    return;
  }
  var label=match==='matched'?'مطابق':match==='near'?'قريب':'بلا إشارة موقع';
  acceptProof(methodLabel+' — '+label+(d!=null?' ('+fmt(d)+' مترًا)':''));
}
scanCode=async function(){
  var c=custById(state.visitCustomerId);
  var code=(document.getElementById('scanCodeInput').value||'').trim().toUpperCase();
  if(!code){toast('أدخل كود الزيارة المطبوع على ورقة المحل');return;}
  try{
    toast('جارٍ التحقق من الكود…');
    var res=await rpc('verify_visit_code',{p_customer:c._uuid,p_code:code});
    var ok=res&&(res.ok===true||res.valid===true||res.status==='verified'||res.status==='active');
    if(!ok){toast('الكود غير صحيح لهذا المحل — تحقق من الورقة وحاول مجددًا');return;}
    if(!realGPS)await getGPSOnce().catch(function(){});
    acceptVerifiedProof(c,'مسح الكود');
  }catch(e){toast('تعذّر التحقق من الكود: '+e.message);}
};
manualRefSubmit=function(){
  var c=custById(state.visitCustomerId);
  var v=(document.getElementById('manualRef').value||'').trim();
  if(!v){toast('أدخل الرقم المرجعي المطبوع تحت الكود');return;}
  if(!c.ref){
    toast('لا يوجد رقم مرجعي صادر لهذا المحل — أصدر ورقة الكود أولًا أو استخدم مسار الاستثناء');return;
  }
  if(v.toUpperCase()!==String(c.ref).toUpperCase()){
    toast('الرقم المرجعي لا يطابق كود هذا المحل');return;
  }
  state.proofMatch=proofDistance(c)!=null&&proofDistance(c)<=150?'matched':'no_signal';
  state.proofDistance=proofDistance(c);
  acceptProof('رقم مرجعي يدوي');
};
retryLocation=function(){
  closeSheet();
  getGPSOnce().then(function(p){
    toast('أُعيد التقاط الموقع — دقة GPS: '+fmt(Math.round(p.acc))+' م');
    if(state.screen==='scan')renderScan();
  }).catch(function(e){toast(e.message);});
};
codeSheet=async function(id){
  var c=custById(id);
  if(!issuedCodes[c._uuid]&&navigator.onLine){
    try{
      toast('جارٍ إصدار كود الزيارة من الخادم…');
      var res=await rpc('issue_visit_code',{p_customer:c._uuid});
      if(res&&res.code){issuedCodes[c._uuid]=res.code;c.ref=res.short_reference||c.ref;c.code='pending';}
    }catch(e){toast('تعذّر إصدار الكود: '+e.message);}
  }
  var code=issuedCodes[c._uuid]||'';
  openSheet('ورقة كود الزيارة',esc(c.name)+' — '+COMPANY.name,
    '<div class="print-sheet" id="printArea"><h3>'+esc(c.name)+'</h3>'
    +'<div class="muted fs12 mb12">'+COMPANY.name+' — '+districtLabel(c.district)+'</div>'
    +'<div class="qr-box"><div id="qrCode"></div></div>'
    +(code?'<div class="center b700">الكود: <span class="ltr">'+esc(code)+'</span></div>'
      :'<div class="center b700">الكود يُصدر من الخادم عند الاتصال ويظهر هنا مرة واحدة للطباعة</div>')
    +'<div class="center b700">الرقم المرجعي: <span class="ltr">'+esc(c.ref||'—')+'</span></div>'
    +instructionText(c)+signHtml(false)+'</div><div class="sp12"></div>'
    +exportBar('code:'+id)
    +(c.code==='pending'?'<button class="btn amber" onclick="confirmCodeDelivery('+id+')">تأكيد تسليم الورقة للعميل</button>':''));
  var el=document.getElementById('qrCode');
  if(el&&code&&typeof QRCode!=='undefined'){
    el.innerHTML='';
    new QRCode(el,{text:code,width:180,height:180,colorDark:'#14313D',colorLight:'#F2F7F9',correctLevel:QRCode.CorrectLevel.M});
  }
};
confirmCodeDelivery=function(id){
  var c=custById(id);
  c.code='delivered';
  if(c._codeUuid)enqueue('rpc',{name:'mark_visit_code_delivered',args:{p_code_id:c._codeUuid}},'تسليم كود '+c.name);
  closeSheet();afterSave('أُكّد تسليم ورقة الكود إلى '+c.name);
  renderScreen(state.screen);
};
confirmRegenerate=async function(id){
  var c=custById(id);
  delete issuedCodes[c._uuid];
  closeSheet();
  await codeSheet(id);
  toast('وُلد كود جديد — الرقم المرجعي '+c.ref);
};
/* ===== الإدارة: طلبات حسابات وموافقة مدير وصلاحيات وشركة ===== */
var origRenderEmployees=renderEmployees;
renderEmployees=function(){
  origRenderEmployees();
  if(state.viewRole!=='manager')return;
  var pending=(DB.requests||[]).filter(function(r){return r.status==='pending';});
  var body=document.getElementById('employeesBody');
  if(!body)return;
  var h='<div class="card" dir="rtl" style="margin-bottom:10px">'
    +'<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap">'
    +'<div><div class="b700">كود انضمام الموظفين لشركتك</div><div class="muted fs12">أعطِ هذا الكود للموظف ليطلب الانضمام إلى شركتك</div></div>'
    +'<bdi class="ltr" style="font-family:monospace;font-size:18px;font-weight:900;background:#FFF4DB;padding:4px 12px;border-radius:8px;color:#0B3B4D">'+esc(COMPANY.joinCode||'—')+'</bdi>'
    +'</div>'
    +'<div style="display:flex;gap:8px;margin-top:8px">'
    +'<input class="input ltr" id="mgrJoinCodeEdit" value="'+esc(COMPANY.joinCode||'')+'" placeholder="مثال: Homs-01" style="text-transform:uppercase">'
    +'<button class="btn primary sm" style="width:auto;white-space:nowrap" onclick="saveManagerJoinCode()">تحديث الكود</button></div></div>'
    +'<div class="sec-title">طلبات الحسابات المعلقة — '+fmt(pending.length)+'</div>';
  if(!pending.length)h+='<div class="card">'+emptyState('users','لا طلبات حسابات معلقة.')+'</div>';
  h+=pending.map(function(r){
    return '<div class="card"><div class="flex-c"><span class="tile-icon amber">'+ic('users',22)+'</span>'
      +'<div class="f1m"><div class="title16">'+esc(r.full_name)+'</div>'
      +'<div class="muted fs12 mt4">'+esc(r.email||'')+' — <span class="ltr">'+esc(r.phone||'')+'</span> — طلب '+(r.requested_role==='supervisor'?'مشرفًا':'مندوبًا')+'</div></div></div>'
      +field('الدور عند الموافقة',sel('apRole-'+r.id,[['representative','مندوب'],['supervisor','مشرف'],['general_manager','مدير عام']],r.requested_role||'representative'))
      +field('القسم المخصص',sel('apSection-'+r.id,[['','بلا قسم']].concat(SECTIONS.map(function(s){return [s._uuid||'',s.name];})),''))
      +field('رقم جوال الموظف','<input class="input ltr" id="apPhone-'+r.id+'" value="'+esc(r.phone||'')+'" placeholder="09XXXXXXXX" inputmode="tel">')
      +'<div class="btn-row"><button class="btn amber" onclick="approveRequest(\''+r.id+'\')">موافقة وإنشاء الحساب</button>'
      +'<button class="btn danger" onclick="rejectRequest(\''+r.id+'\')">رفض</button></div></div>';
  }).join('');
  body.innerHTML=h+body.innerHTML;
};
RENDERERS.employees=renderEmployees;
async function saveManagerJoinCode(){
  var val=(document.getElementById('mgrJoinCodeEdit').value||'').trim().toUpperCase();
  if(!val||val.length<4){toast('أدخل كوداً من 4 أحرف/أرقام على الأقل');return;}
  try{
    var res=await rpc('set_company_join_code',{p_new_code:val});
    COMPANY.joinCode=res.join_code||val;
    toast('تم تحديث كود الشركة: '+COMPANY.joinCode);
    renderEmployees();
  }catch(e){toast('تعذّر تحديث الكود: '+e.message);}
}
approveRequest=async function(id){
  var role=document.getElementById('apRole-'+id).value;
  var section=document.getElementById('apSection-'+id).value||null;
  var phone=normalizeSyPhone((document.getElementById('apPhone-'+id)||{}).value);
  if(!validSyPhone(phone)){toast('أدخل رقم جوال الموظف الصحيح قبل الموافقة — يبدأ بـ 09 ويتكون من 10 أرقام');return;}
  try{
    try{
      await rpc('approve_account_request',{p_request:id,p_role_code:role,p_section_id:section,p_phone:phone});
    }catch(e4){
      var msg=String((e4&&e4.rawMessage)||(e4&&e4.message)||'');
      if(e4&&e4.status===404||msg.indexOf('PGRST202')>=0||msg.indexOf('schema cache')>=0){
        await rpc('approve_account_request',{p_request:id,p_role_code:role,p_section_id:section});
      }else{throw e4;}
    }
    toast('تمت الموافقة على الحساب');
    await loadAll(false);refreshRoleNumbers();renderEmployees();
  }catch(e){toast('تعذّرت الموافقة: '+e.message);}
};
rejectRequest=async function(id){
  try{
    await rpc('reject_account_request',{p_request:id});
    toast('رُفض طلب الحساب');
    await loadAll(false);renderEmployees();
  }catch(e){toast('تعذّر الرفض: '+e.message);}
};
saveAccount=async function(){
  if(!can('createAccounts')){denyPerm('createAccounts');return;}
  var code=(COMPANY&&COMPANY.joinCode)||(ctx&&ctx.join_code)||(ctx&&ctx.company&&ctx.company.join_code)||'';
  if(!code){toast('فعّل كود انضمام لشركتك أولاً من إعدادات الموظفين');return;}
  openSheet('دعوة موظف','',
    '<div dir="rtl" class="card"><p class="para">أرسل هذا الكود للموظف: <b class="ltr">'+esc(code)+'</b><br>يسجّل بإيميله أو بحساب <bdi>Google</bdi> ويختار «الانضمام بكود الشركة»، ثم توافق على طلبه وتحدد دوره وقسمه.</p></div>');
};
toggleAccountActive=function(name){
  var r=reps.filter(function(x){return x.name===name;})[0];
  if(!r)return;
  r.active=!r.active;
  if(r._uuid)enqueue('patch',{table:'profiles',filter:'id=eq.'+r._uuid,row:{is_active:r.active}},(r.active?'تفعيل حساب ':'إيقاف حساب ')+name);
  closeSheet();afterSave(r.active?'فُعّل حساب '+name:'أُوقف حساب '+name);
  renderScreen(state.screen);
};
resetPasswordSheet=function(name){
  openSheet('إعادة تعيين كلمة المرور',esc(name),
    '<div class="card"><p class="para">كلمة مرور الموظف بيده وحده: يطلب استعادتها من شاشة الدخول «نسيت كلمة المرور» فتصله على إيميله، أو يغيرها من إعدادات حسابه. لا يطلع المدير على كلمات مرور موظفيه.</p></div>'
    +'<button class="btn ghost" onclick="closeSheet()">فهمت</button>');
};
saveRepSettings=function(name){
  var r=reps.filter(function(x){return x.name===name;})[0];
  var secEl=document.getElementById('repSection'),modeEl=document.getElementById('repTourMode'),supEl=document.getElementById('repSupervisor');
  if(r&&r._uuid){
    var row={};
    if(secEl){var secRow=SECTIONS.filter(function(s){return s.id===secEl.value;})[0];row.section_id=secRow?secRow._uuid:null;r.section=secEl.value;}
    if(modeEl){row.tour_mode=modeEl.value==='plan'?'fixed_plans':'free_in_section';r.tourMode=modeEl.value;}
    if(Object.keys(row).length)enqueue('patch',{table:'profiles',filter:'id=eq.'+r._uuid,row:row},'إعدادات '+name);
    if(supEl&&supEl.value){
      enqueue('insert',{table:'supervisor_representatives',row:{company_id:ctx.company_id,
        supervisor_id:repUuidByName(supEl.value),representative_id:r._uuid,assigned_by:ctx.profile_id}},'إشراف '+name);
      r.supervisor=supEl.value;
    }
  }
  closeSheet();afterSave('حُفظت إعدادات '+name);renderScreen(state.screen);
};
togglePerm=function(id){
  state.perms[state.permRole][id]=!state.perms[state.permRole][id];
  var code=PERM_CODE_BY_MOCK[id];
  var roleCode=state.permRole==='supervisor'?'supervisor':'representative';
  var roleRow=(DB.roles||[]).filter(function(r){return r.code===roleCode;})[0];
  var permRow=(DB.permissions||[]).filter(function(p){return p.code===code;})[0];
  if(roleRow&&permRow){
    enqueue('upsert',{table:'role_permissions',onConflict:'company_id,role_id,permission_id',
      row:{company_id:ctx.company_id,role_id:roleRow.id,permission_id:permRow.id,
        is_granted:state.perms[state.permRole][id],updated_by:ctx.profile_id}},'صلاحية '+permById(id).name);
  }
  afterSave(null);
  renderScreen(state.screen);
};
toggleSection=function(id){
  state.enabledSections[id]=state.enabledSections[id]===false?true:false;
  lstore('captain-enabled-sections',state.enabledSections);
  renderScreen(state.screen);
};
saveCompanySettings=function(){
  var name=document.getElementById('coName').value.trim()||COMPANY.name;
  var sector=document.getElementById('coSector').value.trim();
  var address=document.getElementById('coAddress').value.trim();
  var prefix=document.getElementById('coPrefix').value.trim()||COMPANY.invPrefix;
  enqueue('patch',{table:'companies',filter:'id=eq.'+ctx.company_id,row:{name:name,address:address||null}},'بيانات الشركة');
  enqueue('upsert',{table:'company_settings',onConflict:'company_id',
    row:{company_id:ctx.company_id,invoice_number_prefix:prefix,updated_by:ctx.profile_id}},'إعدادات الشركة');
  COMPANY.name=name;COMPANY.sector=sector;COMPANY.address=address;COMPANY.invPrefix=prefix;
  closeSheet();afterSave('حُفظت إعدادات شركتك');renderAdmin();
};
sendGeoRequest=function(){
  var name=(document.getElementById('reqGeoName')||{}).value||'';
  var note=(document.getElementById('reqGeoNote')||{}).value||'';
  if(!name.trim()){toast('أدخل اسم الحي أو القسم المطلوب');return;}
  enqueue('insert',{table:'geography_requests',row:{company_id:ctx.company_id,requested_by:ctx.profile_id,
    request_type:'add_neighborhood',proposed_name_ar:name.trim(),status:'pending'}},'طلب جغرافيا '+name.trim());
  geoRequests.unshift({id:geoRequests.length+1,company:COMPANY.name,kind:'إضافة حي',name:name.trim(),
    where:note,by:ME,status:'بانتظار الاعتماد'});
  closeSheet();afterSave('أُرسل طلب الجغرافيا إلى مالك المنصة');renderScreen(state.screen);
};
/* ===== إشعارات وشوارع ومتابعات وإغلاق يوم ===== */
markAllNotif=function(){
  notifications.forEach(function(n){
    if(!n.read&&n._uuid)enqueue('patch',{table:'notifications',filter:'id=eq.'+n._uuid,
      row:{is_read:true,read_at:new Date().toISOString()}},'قراءة إشعار');
    n.read=true;
  });
  renderNotifications();updateChrome();afterSave('عُلّمت كل الإشعارات كمقروءة');
};
var origOpenNotif=openNotif;
openNotif=function(id){
  var n=notifications.filter(function(x){return x.id===id;})[0];
  if(n&&n._uuid&&!n.read)enqueue('patch',{table:'notifications',filter:'id=eq.'+n._uuid,
    row:{is_read:true,read_at:new Date().toISOString()}},'قراءة إشعار');
  origOpenNotif(id);
};
toggleStreet=function(key){
  state.streets[key]=!state.streets[key];
  lstore('captain-streets',state.streets);
  var parts=key.split('|');
  var district=parts[0],idx=parseInt(parts[1],10);
  var list=streetList(district);
  var streetName=list[idx]?list[idx].name:'';
  var nb=nbUuidByName(district);
  var streetRow=(DB.streets||[]).filter(function(s){return s.neighborhood_id===nb&&streetName.indexOf(s.name_ar)>-1;})[0];
  if(streetRow){
    if(state.streets[key]){
      enqueue('insert',{table:'street_coverage',row:{company_id:ctx.company_id,street_id:streetRow.id,
        neighborhood_id:nb,tour_id:state.tourUuid||null,representative_id:ctx.profile_id,
        coverage_percent:100,match_method:'manual_confirmed',coverage_source:'manual_add',created_by:ctx.profile_id}},'تغطية شارع');
    }else{
      enqueue('delete',{table:'street_coverage',filter:'street_id=eq.'+streetRow.id+'&representative_id=eq.'+ctx.profile_id},'إزالة تغطية شارع');
    }
  }
  toast(state.streets[key]?'لُوّن الشارع مغطى':'أُزيل تلوين الشارع');
  afterSave(null);
  renderScreen(state.screen);
};
doneFollowUp=function(id){
  var f=followUps.filter(function(x){return x.id===id;})[0];
  if(f&&f._uuid)enqueue('patch',{table:'customer_followups',filter:'id=eq.'+f._uuid,
    row:{status:'done',completed_at:new Date().toISOString()}},'إنجاز متابعة');
  followUps=followUps.filter(function(x){return x.id!==id;});
  afterSave('أُنجزت المتابعة');renderScreen(state.screen);
};
approveDayClose=function(){
  var names=reportRepNames();
  var rep=names.indexOf(state.reportRep)>-1?state.reportRep:names[0];
  var row=(DB.dayClosures||[]).filter(function(d){return d.representative_id===repUuidByName(rep)&&daysAgoOf(d.closure_date)===0;})[0];
  if(row)enqueue('patch',{table:'day_closures',filter:'id=eq.'+row.id,
    row:{status:'confirmed',confirmed_by:ctx.profile_id,confirmed_at:new Date().toISOString()}},'اعتماد إغلاق يوم '+rep);
  if(state.dayClose)state.dayClose.approvedBy=ME;
  afterSave('اعتمدت إغلاق يوم '+rep);renderReports();
};
/* ===== إقلاع: جلسة محفوظة أو شاشة دخول التخيلية ===== */
async function bootLive(){
  state.offline=!navigator.onLine;
  state.syncQueue=syncTotalCount();
  state.lastSync=lstore('captain-last-sync')||'—';
  var savedStreets=lstore('captain-streets');
  if(savedStreets)state.streets=savedStreets;
  var savedSections=lstore('captain-enabled-sections');
  if(savedSections)state.enabledSections=savedSections;
  if(location.hash&&location.hash.indexOf('access_token')>=0){
    var p=new URLSearchParams(location.hash.slice(1));
    var s={access_token:p.get('access_token'),refresh_token:p.get('refresh_token'),
      expires_at:Date.now()+((Number(p.get('expires_in'))||3600)*1000),user:null};
    if(s.access_token)saveSession(s);
    history.replaceState(null,'',location.pathname+location.search);
  }
  var q=new URLSearchParams(location.search);
  if(q.get('error_description')||q.get('error')){
    toast('تعذّر الدخول عبر Google: '+(q.get('error_description')||q.get('error'))+' — مزوّد Google بانتظار تفعيل المالك في Supabase');
    history.replaceState(null,'',location.pathname);
  }
  var app=capPlugin('App');
  if(app&&app.getLaunchUrl){
    try{
      var lu=await app.getLaunchUrl();
      if(lu&&lu.url&&lu.url.indexOf('auth-callback')>=0){
        if(await handleOAuthCallbackUrl(lu.url))return;
      }
    }catch(e){}
  }
  if(session&&session.access_token){
    if(session.expires_at&&session.expires_at<Date.now())await refreshSession();
    await ensureSessionUser();
    try{await afterLogin();return;}
    catch(e){clearSession();}
  }
  state.stack=['login'];
  showScreen('login');
}

dcSyncNow=async function(){
  var w=state.dayCloseWizard;if(!w)return;
  if(!navigator.onLine){toast('لا اتصال الآن — العمليات باقية في الطابور');return;}
  var res=await syncQueueNow(false);
  if(syncQueueItems().length){toast('بقيت '+fmt(syncQueueItems().length)+' عملية لم تُزامن — راجع طابور المزامنة');return;}
  w.syncOk=true;
  renderDayCloseStep();
  toast(res&&res.done>0?'اكتملت المزامنة: '+fmt(res.done)+' عملية':'كل شيء متزامن');
};
retrySync=async function(){
  if(!navigator.onLine){toast('لا اتصال الآن — بقيت '+fmt(syncQueueItems().length)+' عملية في الطابور وستُزامن عند عودة الشبكة');return;}
  if(!syncQueueItems().length&&!trackQueueItems().length){toast('كل شيء متزامن');return;}
  await syncQueueNow(true);
  syncItems=buildSyncItems();
  closeSheet();
  renderScreen(state.screen);
};
var origDcNext=dcNext;
dcNext=function(){
  var wasStep=state.dayCloseWizard?state.dayCloseWizard.step:0;
  origDcNext();
  if(wasStep===5&&state.dayClose&&!state.dayClose._saved){
    state.dayClose._saved=true;
    var id=luuid();
    enqueue('insert',{table:'day_closures',row:{id:id,company_id:ctx.company_id,
      representative_id:ctx.profile_id,closure_date:datePlus(0),tour_id:state.tourUuid||null,
      status:'submitted',cash_counted_amount:state.dayClose.counted,
      cash_expected_amount:state.dayClose.expected,
      sync_pending_count:syncQueueItems().length,
      summary_snapshot:{receiver:state.dayClose.receiver,vanVariances:state.dayClose.vanVariances},
      submitted_at:new Date().toISOString(),client_uuid:id}},'إغلاق يوم '+ME);
    afterSave(null);
  }
};

RENDERERS.login=renderLogin;
RENDERERS.scan=renderScan;
bootLive();

/* حالة التتبع ظاهرة بعدد النقاط وآخر نقطة في شاشتي الجولة والخريطة */
(function(){
  if(typeof renderTour==='function'){var _rt=renderTour;renderTour=function(){_rt();refreshTrackingStatus();};}
  if(typeof renderMap==='function'){var _rm=renderMap;renderMap=function(){_rm();refreshTrackingStatus();};}
})();

/* ===== أداة تصحيح حدود الحي للمدير: نقاط باللمس على الخريطة وحفظ في القاعدة =====
   حدود OpenStreetMap الحقيقية لعشرة أحياء فقط؛ الباقي تقريبي مصرّح ويصححه المدير هنا */
var boundaryEdit=null;
function boundarySourceLabel(){
  var g=DISTRICT_GEO[state.district];
  if(!g)return 'لا حدود مرسومة لهذا الحي بعد';
  return g.s==='osm'?'حدود حقيقية من OpenStreetMap':'حدود تقريبية — صححها بنقاط على الخريطة';
}
function injectBoundaryTool(){
  if(state.viewRole!=='manager')return;
  var body=document.getElementById('mapBody');if(!body)return;
  if(body.querySelector('#capBoundaryTool'))return;
  var div=document.createElement('div');div.id='capBoundaryTool';
  div.style.cssText='margin:0 0 8px;padding:8px 12px;border-radius:12px;background:var(--cap-surface,#fff);border:1px solid var(--cap-border,#ddd);font-size:13px;font-weight:700;text-align:center';
  div.innerHTML=esc(districtLabel(state.district))+' — '+boundarySourceLabel()
    +' <button type="button" class="btn ghost sm" onclick="startBoundaryEdit()">تصحيح الحدود</button>';
  body.insertBefore(div,body.firstChild);
}
function startBoundaryEdit(){
  var map=maps.mainMap;
  if(!map){toast('افتح خريطة الحي أولًا');return;}
  stopBoundaryEdit(false);
  boundaryEdit={points:[],markers:[],line:null,map:map};
  map.on('click',onBoundaryClick);
  var bar=document.getElementById('capBoundaryTool');
  if(bar)bar.innerHTML='المس الخريطة لوضع نقاط حدود '+esc(districtLabel(state.district))+' بالترتيب حول الحي'
    +' <span id="capBoundaryCount">0 نقطة</span>'
    +' <button type="button" class="btn ghost sm" onclick="undoBoundaryPoint()">تراجع</button>'
    +' <button type="button" class="btn ghost sm" onclick="clearBoundaryPoints()">مسح</button>'
    +' <button type="button" class="btn primary sm" onclick="saveBoundaryEdit()">حفظ الحدود</button>'
    +' <button type="button" class="btn ghost sm" onclick="stopBoundaryEdit(true)">إلغاء</button>';
  toast('المس الخريطة لوضع نقاط الحدود بالترتيب');
}
function onBoundaryClick(e){
  if(!boundaryEdit)return;
  boundaryEdit.points.push([e.latlng.lat,e.latlng.lng]);
  var mk=L.circleMarker(e.latlng,{radius:6,color:'#C0392B',weight:2,fillColor:'#fff',fillOpacity:1}).addTo(boundaryEdit.map);
  boundaryEdit.markers.push(mk);
  redrawBoundaryLine();
}
function redrawBoundaryLine(){
  if(!boundaryEdit)return;
  if(boundaryEdit.line)boundaryEdit.map.removeLayer(boundaryEdit.line);
  if(boundaryEdit.points.length>1){
    boundaryEdit.line=L.polygon(boundaryEdit.points,{color:'#C0392B',weight:3,dashArray:'6 4',fillOpacity:0.08}).addTo(boundaryEdit.map);
  }
  var c=document.getElementById('capBoundaryCount');
  if(c)c.textContent=fmt(boundaryEdit.points.length)+' نقطة';
}
function undoBoundaryPoint(){
  if(!boundaryEdit||!boundaryEdit.points.length)return;
  boundaryEdit.points.pop();
  var mk=boundaryEdit.markers.pop();if(mk)boundaryEdit.map.removeLayer(mk);
  redrawBoundaryLine();
}
function clearBoundaryPoints(){
  if(!boundaryEdit)return;
  boundaryEdit.markers.forEach(function(mk){boundaryEdit.map.removeLayer(mk);});
  boundaryEdit.points=[];boundaryEdit.markers=[];redrawBoundaryLine();
}
function stopBoundaryEdit(rerender){
  if(boundaryEdit){
    boundaryEdit.map.off('click',onBoundaryClick);
    boundaryEdit.markers.forEach(function(mk){boundaryEdit.map.removeLayer(mk);});
    if(boundaryEdit.line)boundaryEdit.map.removeLayer(boundaryEdit.line);
    boundaryEdit=null;
  }
  if(rerender)renderMap();
}
async function saveBoundaryEdit(){
  if(!boundaryEdit||boundaryEdit.points.length<3){toast('ضع ثلاث نقاط على الأقل حول الحي');return;}
  var nb=(DB.neighborhoods||[]).filter(function(n){return n.name_ar===state.district;})[0];
  if(!nb){toast('الحي غير موجود في القاعدة');return;}
  var ring=boundaryEdit.points.map(function(p){return [p[1],p[0]];});
  ring.push(ring[0].slice());
  try{
    var res=await rpc('save_neighborhood_boundary',{p_neighborhood:nb.id,
      p_geojson:{type:'Polygon',coordinates:[ring]}});
    DISTRICT_GEO[state.district]={s:'approx',r:boundaryEdit.points.slice()};
    stopBoundaryEdit(false);
    toast('حُفظت حدود '+districtLabel(state.district)+' في القاعدة ('+fmt(res&&res.points||ring.length)+' نقطة)');
    renderMap();
  }catch(e){toast('تعذّر حفظ الحدود: '+e.message);}
}
(function(){
  if(typeof renderMap==='function'){var _rm2=renderMap;renderMap=function(){_rm2();injectBoundaryTool();};}
})();

/* ===== إعدادات الشركة العامة لأول مرة: قائمة متعددة لمحافظات سوريا فقط ===== */
var SYRIA_GOVERNORATES=[
  'حمص','دمشق','ريف دمشق','حلب','حماة','اللاذقية','طرطوس',
  'إدلب','دير الزور','الرقة','الحسكة','درعا','السويداء','القنيطرة'
];
function openFirstTimeSetup(){
  if(state.viewRole!=='manager'||COMPANY.setupCompleted!==false)return;
  var selected=Array.isArray(COMPANY.operatingCities)?COMPANY.operatingCities:(COMPANY.city?[COMPANY.city]:[]);
  var citiesHtml='<div dir="rtl" style="display:grid;grid-template-columns:1fr 1fr;gap:8px;margin-top:6px">'
    +SYRIA_GOVERNORATES.map(function(gov){
      var checked=selected.indexOf(gov)>=0?' checked':'';
      return '<label style="display:flex;align-items:center;gap:8px;padding:10px 12px;border:1px solid var(--cap-border,#D8E4E9);border-radius:10px;background:var(--cap-surface,#fff);cursor:pointer;font-weight:700;font-size:13px">'
        +'<input type="checkbox" class="fts-gov-cb" value="'+esc(gov)+'"'+checked+' style="width:18px;height:18px;accent-color:var(--cap-primary,#0B3B4D)">'
        +'<span>'+esc(gov)+'</span></label>';
    }).join('')
    +'</div>';
  var html='<div class="card" dir="rtl"><p class="para">هذه هي المرة الأولى لدخول مدير الشركة. حدّد محافظات سوريا التي توزّع فيها شركتك منتجاتها، وأدخل إعداداتك العامة — وستُطبَّق تلقائيًا ودائمًا لكل المرات والمستخدمين ولن يُطلب إدخالها مجددًا.</p></div>'
    +field('اسم الشركة','<input class="input text-right" dir="rtl" id="ftsName" value="'+esc(COMPANY.name||'')+'" placeholder="اسم الشركة">')
    +field('محافظات التوزيع في سوريا (اختر محافظة أو أكثر)',citiesHtml)
    +field('المدينة الرئيسية للشركة',sel('ftsMainCity',SYRIA_GOVERNORATES.map(function(g){return [g,g];}),COMPANY.city||'حمص'))
    +field('عنوان الشركة (اختياري)','<input class="input text-right" dir="rtl" id="ftsAddress" value="'+esc(COMPANY.address||'')+'" placeholder="الشارع / المنطقة">')
    +field('رمز العملة','<input class="input ltr" id="ftsCurCode" value="'+esc(COMPANY.currencyCode||'SYP')+'" placeholder="SYP / USD">')
    +field('اسم / رمز العملة المعروض','<input class="input text-right" dir="rtl" id="ftsCurSym" value="'+esc(state.currencyUnit||'ل.س')+'" placeholder="ل.س">')
    +field('بادئة رقم الفاتورة','<input class="input ltr" id="ftsPrefix" value="'+esc(COMPANY.invPrefix||'INV')+'" placeholder="INV">')
    +field('الخانات العشرية للمبالغ',sel('ftsDec',[['0','0 (بدون كسور)'],['2','2 (مثال: 10.50)']],String(state.currencyDecimals||0)))
    +field('مقاس ورق الفاتورة الافتراضي',sel('ftsInvPaper',[['thermal_80','رول 80 مم'],['thermal_58','رول 58 مم'],['a4','A4']],'thermal_80'))
    +field('مقاس ورق التقارير الافتراضي',sel('ftsRepPaper',[['a4','A4'],['thermal_80','رول 80 مم'],['thermal_58','رول 58 مم']],'a4'))
    +'<button class="btn amber" onclick="saveFirstTimeSetup()">حفظ الإعدادات وتثبيتها نهائيًا</button>';
  openSheet('إعداد الشركة لأول مرة','تُطلب مرة واحدة فقط وتُحفظ للجميع',html);
}
async function saveFirstTimeSetup(){
  var name=(document.getElementById('ftsName').value||'').trim();
  var checkedCities=[].slice.call(document.querySelectorAll('.fts-gov-cb:checked')).map(function(el){return el.value;});
  var address=(document.getElementById('ftsAddress').value||'').trim();
  var curCode=(document.getElementById('ftsCurCode').value||'SYP').trim().toUpperCase();
  var curSym=(document.getElementById('ftsCurSym').value||curCode).trim();
  var prefix=(document.getElementById('ftsPrefix').value||'INV').trim().toUpperCase();
  var dec=parseInt(document.getElementById('ftsDec').value,10)||0;
  var invPaper=document.getElementById('ftsInvPaper').value||'thermal_80';
  var repPaper=document.getElementById('ftsRepPaper').value||'a4';
  if(!name){toast('أدخل اسم الشركة أولًا');return;}
  if(!checkedCities.length){toast('اختر محافظة سورية واحدة على الأقل من قائمة التوزيع');return;}
  var mainCity=(document.getElementById('ftsMainCity')||{}).value||checkedCities[0];
  if(checkedCities.indexOf(mainCity)<0)checkedCities.unshift(mainCity);
  try{
    toast('جارٍ حفظ إعدادات الشركة…');
    try{
      await rpc('complete_company_setup',{
        p_company_name:name,p_city_name:mainCity,p_address:address||null,
        p_currency_code:curCode,p_currency_symbol:curSym,
        p_invoice_prefix:prefix,p_decimal_places:dec,
        p_rounding_step:dec>0?0.01:1,p_invoice_paper:invPaper,p_report_paper:repPaper,
        p_operating_cities:checkedCities
      });
    }catch(e1){
      /* توافق احتياطي إن لم تُطبّق هجرة 0015 بعد */
      await rpc('complete_company_setup',{
        p_company_name:name,p_city_name:mainCity,p_address:address||null,
        p_currency_code:curCode,p_currency_symbol:curSym,
        p_invoice_prefix:prefix,p_decimal_places:dec,
        p_rounding_step:dec>0?0.01:1,p_invoice_paper:invPaper,p_report_paper:repPaper
      });
    }
    COMPANY.name=name;COMPANY.city=mainCity;COMPANY.operatingCities=checkedCities;
    COMPANY.address=address;COMPANY.currencyCode=curCode;COMPANY.invPrefix=prefix;COMPANY.setupCompleted=true;
    state.city=mainCity;state.currencyUnit=curSym;state.currencyDecimals=dec;
    lstore('captain-operating-cities',checkedCities);
    closeSheet();
    toast('حُفظت إعدادات شركتك ('+fmt(checkedCities.length)+' محافظات) وستُطبّق دائمًا');
    await loadAll(false);refreshRoleNumbers();renderScreen(state.screen);
  }catch(e){toast('تعذّر حفظ الإعدادات: '+e.message);}
}

/* ===== تعدد مدن الشركة وبناء خطة حي بعدد زبائنها الحقيقي =====
   مصدر واحد: company_settings.operating_cities + default_city_name رئيسية.
   كل الشاشات ترى مدن التشغيل كلها، والخطة تختار مدينة فقسمًا فأحياء
   بمعرفاتها الحقيقية وعدد زبائن كل حي من القاعدة، ولا قسم اصطناعي
   ولا مندوب فارغ ينهار به الحفظ. */
companyCities=function(){
  var cities=(COMPANY.operatingCities&&COMPANY.operatingCities.length)?COMPANY.operatingCities.slice():(COMPANY.city?[COMPANY.city]:[]);
  return cities;
};
function planCitySections(city){
  return SECTIONS.filter(function(s){return s.city===city&&s._uuid;});
}
function planNbTreeIds(nbId){
  var ids=[nbId];
  (DB.neighborhoods||[]).forEach(function(n){if(n.parent_neighborhood_id===nbId&&ids.indexOf(n.id)<0)ids.push(n.id);});
  return ids;
}
function planDistrictRows(secUuid){
  var counts={};
  (DB.customers||[]).forEach(function(c){if(c.neighborhood_id)counts[c.neighborhood_id]=(counts[c.neighborhood_id]||0)+1;});
  return (DB.neighborhoods||[]).filter(function(n){return n.section_id===secUuid&&!n.parent_neighborhood_id;})
    .map(function(n){
      var total=planNbTreeIds(n.id).reduce(function(a,id){return a+(counts[id]||0);},0);
      return {id:n.id,name:n.name_ar,count:total};
    });
}
function planDistrictsLiveHtml(secUuid){
  var rows=planDistrictRows(secUuid);
  if(!rows.length)return '<div class="card">لا أحياء مسجلة في هذا القسم بعد — أضف الأحياء أولًا من إدارة الجغرافيا.</div>';
  return '<div class="b700 mb4">أحياء الخطة</div>'+rows.map(function(r){
    return '<div class="switch-row"><div class="grow"><div class="b700">'+esc(r.name)+'</div>'
      +'<div class="muted note12 mt4">'+fmt(r.count)+' عميلًا مسجلًا في هذا الحي</div></div>'
      +'<button class="switch plan-dist-switch" data-nb="'+r.id+'" data-district="'+esc(r.name)+'" role="switch" aria-checked="false" onclick="this.classList.toggle(\'on\');this.setAttribute(\'aria-checked\',this.classList.contains(\'on\'))"></button></div>';
  }).join('');
}
planCityChanged=function(){
  var city=document.getElementById('planCity').value;
  var secs=planCitySections(city);
  document.getElementById('planSection').innerHTML=secs.map(function(s){return '<option value="'+s._uuid+'">'+esc(s.name)+'</option>';}).join('');
  document.getElementById('planDistricts').innerHTML=secs.length?planDistrictsLiveHtml(secs[0]._uuid):'<div class="card">لا أقسام حقيقية في '+esc(city)+' بعد.</div>';
};
planSectionChanged=function(){
  document.getElementById('planDistricts').innerHTML=planDistrictsLiveHtml(document.getElementById('planSection').value);
};
createPlanSheet=function(){
  var cities=companyCities();
  var city=cities.indexOf(state.city)>-1?state.city:(COMPANY.city||cities[0]||'حمص');
  var secs=planCitySections(city);
  var repOpts=reps.filter(function(r){return r._uuid;}).map(function(r){return [r._uuid,r.name];});
  if(!repOpts.length&&ctx)repOpts=[[ctx.profile_id,ME+' (أنا)']];
  openSheet('بناء خطة أسبوعية','مدينة فقسم فأحياء بعدد زبائن كل حي',
    field('اسم الخطة','<input class="input" id="planName" placeholder="مثال: خطة الاثنين">')
    +field('اليوم',sel('planDay',WEEK_DAYS,todayName()))
    +field('المندوب',sel('planRep',repOpts,ctx?ctx.profile_id:''))
    +field('المدينة',sel('planCity',cities.map(function(c){return [c,c];}),city,'planCityChanged()'))
    +field('القسم',sel('planSection',secs.map(function(s){return [s._uuid,s.name];}),secs.length?secs[0]._uuid:'','planSectionChanged()'))
    +'<div id="planDistricts">'+(secs.length?planDistrictsLiveHtml(secs[0]._uuid):'<div class="card">لا أقسام حقيقية في هذه المدينة بعد.</div>')+'</div>'
    +'<button class="btn primary" onclick="savePlan()">حفظ الخطة</button>');
};
savePlan=async function(){
  var name=document.getElementById('planName').value.trim();
  if(!name){toast('أدخل اسم الخطة');return;}
  var secUuid=document.getElementById('planSection').value;
  if(!secUuid){toast('لا قسم حقيقي في هذه المدينة — أضف قسمًا أولًا');return;}
  var repUuid=document.getElementById('planRep').value||(ctx&&ctx.profile_id);
  if(!repUuid){toast('اختر مندوب الخطة');return;}
  var picked=[].slice.call(document.querySelectorAll('.plan-dist-switch.on'))
    .map(function(el){return {id:el.getAttribute('data-nb'),name:el.getAttribute('data-district')};});
  if(!picked.length){toast('اختر حيًا واحدًا على الأقل للخطة');return;}
  var dayName=document.getElementById('planDay').value;
  var weekday=WEEK_DAYS.indexOf(dayName);
  if(weekday<0)weekday=new Date().getDay();
  var planId=luuid();
  var planRow={id:planId,company_id:ctx.company_id,name:name,
    representative_id:repUuid,section_id:secUuid,
    weekday:weekday,status:'approved',created_by:ctx.profile_id};
  var nbRows=picked.map(function(p,i){
    return {company_id:ctx.company_id,plan_id:planId,neighborhood_id:p.id,sort_order:i+1};
  });
  var seenCust={};
  var custRows=[];
  picked.forEach(function(p){
    var nbIds=planNbTreeIds(p.id);
    (DB.customers||[]).filter(function(c){return nbIds.indexOf(c.neighborhood_id)>=0;}).forEach(function(c){
      if(seenCust[c.id])return;
      seenCust[c.id]=true;
      custRows.push({company_id:ctx.company_id,plan_id:planId,
        customer_id:c.id,sort_order:(custRows.length+1)*10,added_by:ctx.profile_id});
    });
  });
  var custCount=custRows.length;
  var savedDirect=false;
  if(navigator.onLine){
    try{
      toast('جارٍ حفظ الخطة…');
      await api('/rest/v1/distribution_plans',{method:'POST',headers:{Prefer:'return=minimal'},body:planRow});
      if(nbRows.length)await api('/rest/v1/plan_neighborhoods',{method:'POST',headers:{Prefer:'return=minimal'},body:nbRows});
      if(custRows.length)await api('/rest/v1/plan_customers',{method:'POST',headers:{Prefer:'return=minimal'},body:custRows});
      savedDirect=true;
    }catch(e){
      if(e&&e.status>=400&&e.status<500){
        toast('تعذّر حفظ الخطة: '+e.message);
        return;
      }
    }
  }
  if(!savedDirect){
    enqueue('insert',{table:'distribution_plans',row:planRow},'خطة '+name);
    nbRows.forEach(function(r,i){enqueue('insert',{table:'plan_neighborhoods',row:r},'حي خطة '+(picked[i]?picked[i].name:''));});
    custRows.forEach(function(r){enqueue('insert',{table:'plan_customers',row:r},'عميل خطة');});
  }
  if(DB.plans)DB.plans.unshift(planRow);
  if(DB.planNb)nbRows.forEach(function(r){DB.planNb.push(r);});
  if(DB.planCust)custRows.forEach(function(r){DB.planCust.push(r);});
  var secRow=SECTIONS.filter(function(s){return s._uuid===secUuid;})[0]||{};
  var repRow=reps.filter(function(r){return r._uuid===repUuid;})[0]||{};
  plans.unshift({id:plans.length+1,_uuid:planId,name:name,day:dayName,rep:repRow.name||ME,
    section:secRow.id||'',districts:picked.map(function(p){return p.name;}),customers:custCount,done:0,status:'مجدولة'});
  closeSheet();
  if(savedDirect)toast('حُفظت الخطة: '+fmt(picked.length)+' حي و'+fmt(custCount)+' عميلًا');
  else afterSave('حُفظت الخطة في طابور المزامنة: '+fmt(picked.length)+' حي و'+fmt(custCount)+' عميلًا');
  renderPlans();
};
visibleCustomers=function(list){
  if(state.viewRole==='manager')return list.slice();
  if(state.viewRole==='supervisor'){
    var secs=reps.filter(function(r){return teamRepNames().indexOf(r.name)>-1;}).map(function(r){return r.section;});
    return list.filter(function(c){return secs.indexOf(c.section)>-1||myBalance(c)!==null;});
  }
  return list.slice();
};

/* ===== نظام واجهة الشاشات التسع المحسنة (قبل/بعد المعتمدة) ===== */
(function(){
  var css=document.createElement('style');
  css.textContent=[
    '.btn,.iconbtn,.switch,button{min-height:48px}',
    '.btn.sm{min-height:48px;padding-inline:16px}',
    'body{font-size:16px}',
    '.mono,.ltr,bdi{font-variant-numeric:tabular-nums}',
    'input,select,textarea{min-height:48px;font-size:16px}',
    '.cust-dot{border:2px solid #fff;box-shadow:0 1px 5px rgba(0,0,0,.45)}',
    '.empty-state button,.card .btn{margin-top:8px}',
    '@media (prefers-contrast:more){.muted{color:#334155!important}.btn{outline:2px solid currentColor}}'
  ].join('\n');
  document.head.appendChild(css);
})();

/* ===== تنقل ورئيسية بحسب مهمة كل دور ===== */
navItems=function(){
  var r=state.viewRole;
  function n(id,label,icon,fn,center){return {id:id,label:label,icon:icon,fn:fn,center:center};}
  var home=n('home',r==='manager'?'الملخص':'يومي','home',"goRoot('home')");
  var cust=n('customers','العملاء','users',"goRoot('customers')");
  var map=n('map','الخريطة','map',"goRoot('map')",true);
  var more=n('more','المزيد','more',"goRoot('more')");
  NAV_PARENT.fin=NAV_PARENT.wh=NAV_PARENT.stock='more';
  if(r==='manager'){
    delete NAV_PARENT.fin;delete NAV_PARENT.wh;NAV_PARENT.stock='wh';
    return [home,n('fin','المبيعات','wallet',"go('fin')"),n('mgmt','الإدارة','building',"go('mgmt')"),n('wh','المخزون','box',"go('wh')"),more];
  }
  if(r==='supervisor')return [home,n('reps','فريقي','users',"openReps('team')"),map,cust,more];
  delete NAV_PARENT.stock;
  return [home,cust,map,n('stock','سيارتي','truck',"openStock('van')"),more];
};
var _roleHome=renderHome;
renderHome=function(){
  _roleHome();
  var body=document.getElementById('homeBody');if(!body)return;
  body.querySelectorAll('.action-grid').forEach(function(grid){var t=grid.previousElementSibling;if(t&&t.classList.contains('sec-title'))t.remove();grid.remove();});
  var tasks={
    rep:[['route','ابدأ جولتي','خطة اليوم والتتبع',"go('tour')"],['receipt','فاتورة جديدة','بيع وقبض',"openInvoice()"],['wallet','إغلاق يومي','النقد والجرد والمزامنة',"openDayCloseWizard()"]],
    supervisor:[['users','متابعة فريقي','من في جولة ومن لم يبدأ',"openReps('follow')"],['plan','خطط التوزيع','خطة كل مندوب',"go('plans')"],['truck','طلبيات التحميل','سيارات فريقي',"openStock('orders')"]],
    manager:[['users','طلبات الانضمام والموظفون','الموافقة وتحديد الدور',"go('employees')"],['truck','طلبيات التحميل','اعتماد أو رفض',"openStock('orders')"],['plan','خطط التوزيع','الأحياء والمندوبون',"go('plans')"],['shield','البيع بالسالب','سماح أو منع',"stockRuleSheet()"]]
  }[state.viewRole]||[];
  body.insertAdjacentHTML('afterbegin','<div class="sec-title">مهامي</div><div class="action-grid">'+tasks.map(function(x){
    return '<button class="action-tile" onclick="'+x[3]+'"><span class="tile-icon">'+ic(x[0],22)+'</span><span class="grow"><span class="t">'+x[1]+'</span><span class="s">'+x[2]+'</span></span></button>';
  }).join('')+'</div>');
};
async function stockRuleSheet(){
  try{
    var r=await rest('company_settings','select=block_negative_stock&company_id=eq.'+ctx.company_id);
    var on=!!(r&&r[0]&&r[0].block_negative_stock);
    openSheet('البيع بالسالب','',
      '<div dir="rtl" class="card"><p class="para">الحالة: <b>'+(on?'ممنوع':'مسموح')+'</b><br>قبل المنع اجرد المستودع والسيارات، وإلا سيُرفض بيع المواد التي رصيدها المسجل لا يكفي.</p></div>'
      +'<button class="btn primary" onclick="setStockRule('+(!on)+')">'+(on?'السماح بالسالب':'منع السالب')+'</button>');
  }catch(e){toast('تعذّر قراءة الإعداد: '+e.message);}
}
async function setStockRule(on){
  try{await rpc('set_block_negative_stock',{p_on:on});closeSheet();toast(on?'مُنع البيع بالسالب':'سُمح بالبيع بالسالب');}
  catch(e){toast('تعذّر الحفظ: '+e.message);}
}

/* ===== خطة اليوم أولًا: الجولة تفتح على حيها والرئيسية تعرضها ===== */
function repTodayPlan(){var p=state.viewRole==='rep'&&ctx?myPlanToday():null;if(p&&p.status!=='جارية الآن'&&p.day!==todayName())p=null;return p&&p.districts&&p.districts.length?p:null;}
var _planTour=renderTour;
renderTour=function(){
  var p=repTodayPlan();
  if(p&&!state.tourOn&&!state.tourDistrict)state.tourDistrict=p.districts[0];
  _planTour();
};
function openTodayPlan(){var p=repTodayPlan();if(p&&!state.tourOn)state.tourDistrict=p.districts[0];go('tour');}
var _planHome=renderHome;
renderHome=function(){
  _planHome();
  var p=repTodayPlan(),body=document.getElementById('homeBody');
  if(!p||!body)return;
  body.insertAdjacentHTML('afterbegin','<div class="card"><h3>خطة اليوم: '+esc(p.name)+'</h3><p class="para">'+esc(p.districts.join('، '))+'</p><button class="btn amber" onclick="openTodayPlan()">ابدأ من خطة اليوم</button></div>');
};

/* ===== لا تحرّك ولا بيع بسيارة فارغة دون علم ===== */
function myVanEmpty(){return state.viewRole==='rep'&&!MATERIALS.some(function(m){return vanQty(ME,m.id)>0;});}
var _startTour=startTourHere;
startTourHere=function(fromPlan){
  if(!myVanEmpty())return _startTour(fromPlan);
  openSheet('سيارتك فارغة','',
    '<div class="card"><p class="para">لا توجد بضاعة مسجلة في سيارتك. اطلب تحميلاً، أو ابدأ جولة تحصيل وزيارات دون بيع.</p></div>'
    +'<button class="btn amber" onclick="closeSheet();openStock(\'orders\')">طلب تحميل</button><div class="sp12"></div>'
    +'<button class="btn ghost" onclick="closeSheet();startCollectTour('+(!!fromPlan)+')">جولة بلا بيع</button>');
};
function startCollectTour(fromPlan){_startTour(fromPlan);}
function overVan(items){
  if(state.viewRole!=='rep'||!items)return false;
  var need={};items.forEach(function(it){var m=matById(it.mat);need[it.mat]=(need[it.mat]||0)+it.qty*unitFactorFor(m,it.unit);});
  return Object.keys(need).some(function(id){return need[id]>vanQty(ME,matById(id).id);});
}
var _sellVisit=saveVisit;
saveVisit=function(){if(state.visitResult==='sold'&&overVan(visitItems)){toast('الكمية أكبر من رصيد سيارتك');return;}return _sellVisit();};
var _sellInvoice=saveInvoice;
saveInvoice=function(){if(overVan(state.invItems)){toast('الكمية أكبر من رصيد سيارتك');return;}return _sellInvoice();};

#!/usr/bin/env python3
"""يولّد www/index.html حرفيًا من التخيلية المعتمدة.

المصدر الوحيد للواجهة: ~/workspace/ts-spaces/ayman-van-sales-lwjh-ltkhyly-lkml/index.html
يُخفى فقط: إطار الهاتف، مبدل الأدوار، قائمة الشاشات الجانبية، لوحة مالك المنصة
داخل الهاتف، وشريط الحالة التجريبي. تُستبدل البيانات التجريبية بفراغ تُملأ من
قاعدة Captain الحية عبر tools/live.js. المكتبات والخط مضمنة محليًا ليعمل
التطبيق دون اتصال، ويُقسّم الناتج أجزاء لرفع GitHub وسير العمل يعيد تجميعها.
"""
import base64
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOCK = pathlib.Path.home() / "workspace/ts-spaces/ayman-van-sales-lwjh-ltkhyly-lkml/index.html"


def must_sub(pattern, repl, s, name, flags=0):
    out, n = re.subn(pattern, repl, s, count=1, flags=flags)
    if n != 1:
        sys.exit(f"build_www: لم يُعثر على {name}")
    return out


def block(var, s):
    """يستبدل كتلة var NAME=[...]; أو {...}; كاملة بفراغ."""
    m = re.search(r"var " + var + r"=", s)
    if not m:
        sys.exit(f"build_www: لا كتلة {var}")
    i = m.end()
    opener = s[i]
    closer = {"[": "]", "{": "}"}[opener]
    depth = 0
    in_str = None
    esc = False
    j = i
    while j < len(s):
        ch = s[j]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        elif ch in "'\"`":
            in_str = ch
        elif ch == opener:
            depth += 1
        elif ch == closer:
            depth -= 1
            if depth == 0:
                break
        j += 1
    if depth != 0:
        sys.exit(f"build_www: لم يُغلق قوس الكتلة {var}")
    if j + 1 >= len(s) or s[j + 1] != ";":
        sys.exit(f"build_www: الكتلة {var} غير متبوعة بفاصلة منقوطة")
    empty = "[]" if opener == "[" else "{}"
    return s[: m.start()] + f"var {var}={empty};" + s[j + 2 :]


def main():
    mock = MOCK.read_text(encoding="utf-8", errors="ignore")
    head = mock[: mock.find("</head>")]
    style = mock[mock.find("<style>") + 7 : mock.find("</style>")]
    script_start = mock.rfind("<script>")
    script = mock[script_start + 8 : mock.rfind("</script>")]

    # ===== إفراغ البيانات التجريبية: تُملأ حية من Supabase =====
    script = must_sub(r"var ME='[^']*';", "var ME='';", script, "ME")
    script = block("PEOPLE", script)
    script = must_sub(
        r"var COMPANY=\{.*?\};",
        "var COMPANY={id:'',name:'',sector:'',city:'حمص',phone:'',address:'',invPrefix:'INV',manager:'',plan:'',planLimit:0,repsUsed:0,status:'',renewal:'',since:''};",
        script, "COMPANY", flags=re.S)
    script = block("PLATFORM_COMPANIES", script)
    script = script.replace("var PLATFORM_COMPANIES=[];",
                            "var PLATFORM_COMPANIES=[COMPANY]; /* لوحة المنصة مخفية داخل الهاتف */")
    # أعداد التصنيفات التجريبية تصير صفرًا وتُحسب حية
    cats = re.search(r"var CATS=\[.*?\];", script, re.S)
    if cats:
        script = script[: cats.start()] + re.sub(r"n:\d+", "n:0", cats.group(0)) + script[cats.end():]
    for var in ["customers", "plans", "planExceptions", "reps", "MATERIALS",
                "GENERAL_ACCOUNTS", "invoicesLog", "cheques", "vanLoads",
                "returnsLog", "VAN_STOCK", "loadOrders", "expensesLog",
                "geoRequests", "proofLog", "notifications", "syncItems",
                "followUps", "auditLog"]:
        script = block(var, script)
    script = script.replace("var proofLog={};", "var proofLog={noProof:[],far:[]};")
    script = must_sub(r"var nextCustomerId=\d+;", "var nextCustomerId=1;", script, "nextCustomerId")
    script = re.sub(r"reps\.forEach\(function\(r\)\{r\.active=true;.*?\}\);\n", "", script, count=1, flags=re.S)
    script = re.sub(r"cheques\.push\(.*?\);\n", "", script, count=1, flags=re.S)
    # أرقام الأدوار التجريبية أصفار وتُحسب حية
    rn = re.search(r"var ROLE_NUMBERS=\{.*?\n\};", script, re.S)
    if not rn:
        sys.exit("build_www: لا ROLE_NUMBERS")
    zero = "{sales:0,target:0,visits:'0 / 0',km:'0',results:[0,0,0,0]}"
    script = (script[: rn.start()]
              + "var ROLE_NUMBERS={manager:{today:%s,week:%s,month:%s},supervisor:{today:%s,week:%s,month:%s},rep:{today:%s,week:%s,month:%s}};"
              % ((zero,) * 9)
              + script[rn.end():])
    # حالة ابتدائية بلا عميل/فاتورة تجريبية
    for old, new in [("customerId:15", "customerId:null"),
                     ("visitCustomerId:15", "visitCustomerId:null"),
                     ("invCustomerId:15", "invCustomerId:null"),
                     ("invNo:1042", "invNo:1"),
                     ("lastSync:'اليوم 08:15'", "lastSync:'—'"),
                     ("myPrinter:{name:'طابعة رول بجانبي'", "myPrinter:{name:'طابعة رول'")]:
        if old not in script:
            sys.exit(f"build_www: حالة {old} غير موجودة")
        script = script.replace(old, new)
    # بنود زيارة/فاتورة افتراضية من أول مادة حية لا مواد تجريبية
    script = script.replace("if(!visitItems)visitItems=[{mat:'m1',qty:2},{mat:'m2',qty:4}];",
                            "if(!visitItems)visitItems=MATERIALS.filter(function(x){return x.active;}).slice(0,1).map(function(x){return {mat:x.id,qty:1};});")
    script = script.replace("if(!state.invItems)state.invItems=[{mat:'m1',qty:2},{mat:'m2',qty:6}];",
                            "if(!state.invItems)state.invItems=MATERIALS.filter(function(x){return x.active;}).slice(0,1).map(function(x){return {mat:x.id,qty:1};});")
    script = script.replace("visitItems.push({mat:'m3',qty:1})",
                            "visitItems.push({mat:(MATERIALS.filter(function(x){return x.active;})[0]||{}).id,qty:1})")
    script = script.replace("state.invItems.push({mat:'m3',qty:1})",
                            "state.invItems.push({mat:(MATERIALS.filter(function(x){return x.active;})[0]||{}).id,qty:1})")
    script = script.replace("var pct=Math.min(100,Math.round(n.sales/n.target*100));",
                            "var pct=n.target?Math.min(100,Math.round(n.sales/n.target*100)):0;")
    # تغطية شوارع مخترعة بالهاش تصير صفرًا حتى يلوّنها المندوب/التتبع
    script = must_sub(r"var h=hash\(district\),coveredCount=[^;]+;",
                      "var h=hash(district),coveredCount=0;", script, "coveredCount")
    # موقع GPS التجريبي يصير الموقع الحقيقي
    script = script.replace("var mePos=DISTRICT_GPS[district]||distCoord(district,sec);",
                            "var mePos=(typeof realGPS!=='undefined'&&realGPS)?[realGPS.lat,realGPS.lng]:distCoord(district,sec);")
    script = script.replace("var mePos=DISTRICT_GPS[district]||center;",
                            "var mePos=(typeof realGPS!=='undefined'&&realGPS)?[realGPS.lat,realGPS.lng]:center;")
    script = script.replace(
        "var gpsIcon=L.divIcon({className:'',html:'<div class=\"gps-wrap\"><span class=\"gps-pulse\"></span><span class=\"gps-dot\"></span><span class=\"gps-chip\">دقة GPS: <span class=\"ltr\">8</span> م</span></div>',iconSize:[0,0],iconAnchor:[0,0]});",
        "var gpsAcc=(typeof realGPS!=='undefined'&&realGPS)?Math.round(realGPS.acc):null;"
        "var gpsIcon=L.divIcon({className:'',html:'<div class=\"gps-wrap\"><span class=\"gps-pulse\"></span><span class=\"gps-dot\"></span><span class=\"gps-chip\">'+(gpsAcc!=null?'دقة GPS: <span class=\"ltr\">'+gpsAcc+'</span> م':'جارٍ تحديد الموقع…')+'</span></div>',iconSize:[0,0],iconAnchor:[0,0]});")
    script = script.replace(
        "L.circle(mePos,{radius:45,",
        "L.circle(mePos,{radius:(typeof realGPS!=='undefined'&&realGPS&&realGPS.acc)?Math.max(15,realGPS.acc):45,")
    # تسجيل نقطة GPS لتحديثها حيًا مع الحركة من طبقة الربط
    script = script.replace(
        "L.circle(mePos,{radius:(typeof realGPS!=='undefined'&&realGPS&&realGPS.acc)?Math.max(15,realGPS.acc):45,",
        "window.__capLastCircle=L.circle(mePos,{radius:(typeof realGPS!=='undefined'&&realGPS&&realGPS.acc)?Math.max(15,realGPS.acc):45,")
    script = script.replace(
        "L.marker(mePos,{icon:gpsIcon,interactive:false,zIndexOffset:1000}).addTo(map);",
        "window.__capGps=window.__capGps||{};window.__capGps[elId]={map:map,circle:window.__capLastCircle||null,marker:L.marker(mePos,{icon:gpsIcon,interactive:false,zIndexOffset:1000}).addTo(map)};")
    # وحدات بيع متعددة بأسعار مكررة لكل وحدة: طرد/كرتونة/علبة/قطعة
    script = script.replace(
        "function visitTotal(c){\n  return visitItems.reduce(function(a,it){return a+it.qty*matById(it.mat)[tierForCustomer(c)];},0);\n}",
        "function visitTotal(c){\n  return visitItems.reduce(function(a,it){return a+it.qty*unitPriceFor(matById(it.mat),it.unit,tierForCustomer(c));},0);\n}")
    script = script.replace(
        "return state.invItems.reduce(function(a,it){return a+it.qty*matById(it.mat)[tier];},0);",
        "return state.invItems.reduce(function(a,it){return a+it.qty*unitPriceFor(matById(it.mat),it.unit,tier);},0);")
    script = script.replace(
        """return '<div class="card">'+field('المادة',sel('visitMat'+i,MATERIALS.filter(function(x){return x.active;}).map(function(x){return [x.id,x.name];}),it.mat,"visitItems["+i+"].mat=this.value;renderVisit()"))
          +'<div class="flex-c"><span class="f1">الكمية ('+m.unit+') — سعر الوحدة '+moneyText(m[tierForCustomer(c)])+'</span>'""",
        """return '<div class="card">'+field('المادة',sel('visitMat'+i,MATERIALS.filter(function(x){return x.active;}).map(function(x){return [x.id,x.name];}),it.mat,"visitItems["+i+"].mat=this.value;visitItems["+i+"].unit=null;renderVisit()"))
          +field('وحدة البيع',sel('visitUnit'+i,unitOptions(m),it.unit||m.unit,"visitItems["+i+"].unit=this.value;renderVisit()"))
          +'<div class="flex-c"><span class="f1">الكمية ('+(it.unit||m.unit)+') — سعر الوحدة '+moneyText(unitPriceFor(m,it.unit,tierForCustomer(c)))+' — تساوي '+fmt(it.qty*unitFactorFor(m,it.unit))+' '+m.subUnit+'</span>'""")
    script = script.replace(
        "+kv('قيمة البند',money(it.qty*m[tierForCustomer(c)]))+'</div>';",
        "+kv('قيمة البند',money(it.qty*unitPriceFor(m,it.unit,tierForCustomer(c))))+'</div>';")
    script = script.replace(
        """return '<div class="card">'+field('المادة',sel('invMat'+i,MATERIALS.filter(function(x){return x.active;}).map(function(x){return [x.id,x.name];}),it.mat,"state.invItems["+i+"].mat=this.value;renderInvoice()"))
        +'<div class="flex-c"><span class="f1">الكمية — سعر '+m.unit+' '+moneyText(m[tier])+'<br><span class="muted fs12">في السيارة: '+fmt(m.van)+' '+m.unit+'</span></span>'""",
        """return '<div class="card">'+field('المادة',sel('invMat'+i,MATERIALS.filter(function(x){return x.active;}).map(function(x){return [x.id,x.name];}),it.mat,"state.invItems["+i+"].mat=this.value;state.invItems["+i+"].unit=null;renderInvoice()"))
        +field('وحدة البيع',sel('invUnit'+i,unitOptions(m),it.unit||m.unit,"state.invItems["+i+"].unit=this.value;renderInvoice()"))
        +'<div class="flex-c"><span class="f1">الكمية — سعر '+(it.unit||m.unit)+' '+moneyText(unitPriceFor(m,it.unit,tier))+' — تساوي '+fmt(it.qty*unitFactorFor(m,it.unit))+' '+m.subUnit+'<br><span class="muted fs12">في السيارة: '+fmt(m.van)+' '+m.unit+'</span></span>'""")
    script = script.replace(
        "+kv('قيمة البند',money(it.qty*m[tier]))+'</div>';",
        "+kv('قيمة البند',money(it.qty*unitPriceFor(m,it.unit,tier)))+'</div>';")
    # مساعدات الوحدات داخل سكربت الواجهة نفسه
    script = script.replace(
        "buildScreens();",
        """function matUnits(m){return (m&&m.units&&m.units.length)?m.units:[{name:m?m.unit:'قطعة',factor:1,wholesale:m?m.wholesale:0,half:m?m.half:0,consumer:m?m.consumer:0}];}
function unitOptions(m){return matUnits(m).map(function(u){return [u.name,u.name+' — تساوي '+u.factor+' '+(m?m.subUnit:'قطعة')];});}
function unitOf(m,name){var us=matUnits(m);return us.filter(function(u){return u.name===name;})[0]||us.filter(function(u){return u.name===(m&&m.unit);})[0]||us[0];}
function unitPriceFor(m,name,tier){var u=unitOf(m,name);return Number(u[tier]!=null?u[tier]:(m?m[tier]:0))||0;}
function unitFactorFor(m,name){return Number(unitOf(m,name).factor)||1;}
buildScreens();""",1)
    # معامل التحويل يدخله المستخدم بنفسه: لا رقم مفترض في الخانة
    script = script.replace(
        """+field('معامل التحويل','<input class="input" id="matFactor" inputmode="numeric" value="'+(m?m.factor:12)+'">')""",
        """+field('معامل التحويل — كم وحدة فرعية تساوي الرئيسية','<input class="input" id="matFactor" inputmode="decimal" value="'+(m?m.factor:'')+'" placeholder="أدخل الرقم بنفسك">')""")
    # لا أحياء مختارة مسبقًا في إنشاء خطة
    script = script.replace("plan-dist-switch'+(i<3?' on':'')", "plan-dist-switch'")
    script = script.replace("aria-checked=\"'+(i<3)+'\"", "aria-checked=\"false\"")
    # شريط الحالة التجريبي مخفي: لا عنصر له
    script = script.replace(
        "document.getElementById('statusbar').classList.toggle('on-dark',id==='login');",
        "var _sb=document.getElementById('statusbar');if(_sb)_sb.classList.toggle('on-dark',id==='login');")
    # لا بيانات تجريبية حتى في كود ميت: دخول التخيلية الأصلي ومعاينة الطباعة
    script = script.replace("phoneInputHtml('loginPhone','0933000666')", "phoneInputHtml('loginPhone','')")
    script = script.replace('value="12345678"', 'value=""')
    script = script.replace("placeholder=\"مثال: سوبر ماركت النور\"", "placeholder=\"اسم المحل\"")
    script = script.replace("avatarHtml('سوبر ماركت النور')", "avatarHtml('ع')")
    script = script.replace("pv-name\">سوبر ماركت النور<", "pv-name\">اسم العميل<")
    # ===== إخفاء أدوات التخيلية عند الإقلاع =====
    tail_start = script.find("document.getElementById('sideLogo')")
    if tail_start < 0:
        sys.exit("build_www: ذيل الإقلاع غير موجود")
    script = script[:tail_start] + """/* أدوات التخيلية مخفية: إطار الهاتف ومبدل الأدوار وقائمة الشاشات ولوحة المنصة */
document.addEventListener('click',function(e){var sw=e.target.closest&&e.target.closest('.switch');if(sw)setTimeout(function(){sw.setAttribute('aria-checked',String(sw.classList.contains('on')));},0);});
document.getElementById('sheetBackdrop').addEventListener('click',function(e){
  if(e.target===this)closeSheet();
});
buildScreens();
"""
    # ===== مكتبات وخط محليان مضمنان =====
    leaflet_css = (ROOT / "vendor/leaflet.css").read_text(encoding="utf-8")
    leaflet_js = (ROOT / "vendor/leaflet.js").read_text(encoding="utf-8")
    qrcode_js = (ROOT / "vendor/qrcode.min.js").read_text(encoding="utf-8")
    html2canvas_js = (ROOT / "vendor/html2canvas.min.js").read_text(encoding="utf-8")
    jspdf_js = (ROOT / "vendor/jspdf.umd.min.js").read_text(encoding="utf-8")
    font_faces = ""
    for weight, fname in [(400, "plex-400-arabic.woff2"), (700, "plex-700-arabic.woff2")]:
        data = base64.b64encode((ROOT / "www/fonts" / fname).read_bytes()).decode()
        font_faces += ("@font-face{font-family:'IBM Plex Sans Arabic';font-weight:%d;"
                       "font-display:swap;src:url(data:font/woff2;base64,%s) format('woff2');}\n"
                       % (weight, data))
    live_js = (ROOT / "tools/live.js").read_text(encoding="utf-8")

    # رأس التخيلية بلا روابط مكتبات خارجية للخريطة
    head = re.sub(r'<link rel="stylesheet" href="https://unpkg\.com/leaflet[^>]*>\n?', "", head)
    overrides = """
/* ===== التطبيق الحقيقي: شاشة الجهاز كاملة بلا إطار هاتف تجريبي ===== */
html,body{height:100%;margin:0;padding:0}
body{background:var(--cap-bg)}
.app{position:fixed;inset:0;width:100%;height:100dvh}
.sheet-backdrop{position:fixed;inset:0;z-index:1200}
.toast{position:fixed;z-index:1300}
"""
    html = (head
            + "<style>\n" + leaflet_css + "\n" + font_faces + style + overrides + "</style>\n</head>\n"
            + "<body>\n"
            + '<div class="app" id="app"></div>\n'
            + '<div class="sheet-backdrop" id="sheetBackdrop"><div class="sheet" id="sheet"></div></div>\n'
            + '<div class="toast" id="toast"></div>\n'
            + '<div id="printRoot" aria-hidden="true"></div>\n'
            + "<script>\n" + leaflet_js + "\n</script>\n"
            + "<script>\n" + qrcode_js + "\n</script>\n"
            + "<script>\n" + html2canvas_js + "\n</script>\n"
            + "<script>\n" + jspdf_js + "\n</script>\n"
            + "<script>\n" + script + "\n</script>\n"
            + "<script>\n" + live_js + "\n</script>\n"
            + "</body>\n</html>\n")

    www = ROOT / "www"
    www.mkdir(exist_ok=True)
    (www / "index.html").write_text(html, encoding="utf-8")
    data = html.encode("utf-8")
    parts = www / "parts"
    parts.mkdir(exist_ok=True)
    for old in parts.glob("index.html.part*"):
        old.unlink()
    size = 40000  # حروف لا بايتات: كل جزء UTF-8 سليم لرفع GitHub
    for i in range(0, len(html), size):
        (parts / f"index.html.part{i // size:02d}").write_text(html[i:i + size], encoding="utf-8")
    print(f"www/index.html: {len(data)} bytes, parts: {len(list(parts.glob('index.html.part*')))}")


if __name__ == "__main__":
    main()

///|
fn html(text : String) -> String {
  text
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
  .replace_all(old="'", new="&#39;")
}

///|
fn field(row : Json, name : String) -> Json {
  match row {
    Object(values) => values.get(name).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
fn text_field(row : Json, name : String) -> String {
  match field(row, name) {
    String(value) => value
    Null => ""
    value => value.stringify()
  }
}

///|
fn anchor(report : String, target : String, label : String) -> String {
  "<a href=\"" +
  html(report_link(report, target)) +
  "\">" +
  html(label)
  .replace_all(old="\\", new="\\<wbr>")
  .replace_all(old="/", new="/<wbr>") +
  "</a>"
}

///|
fn decimal_field(row : Json, name : String, scale : Double) -> String {
  match field(row, name) {
    Number(value, ..) => ((value * scale).round() / scale).to_string()
    _ => ""
  }
}

///|
fn delivery_hint(reason : String) -> String {
  if reason.has_prefix("output missing: ") {
    "<strong>成品缺失</strong><br>确认输出目录后，可用 --resume 补齐。<br>"
  } else if reason.has_prefix("output differs from expected bytes: ") {
    "<strong>成品内容不符</strong><br>已保留现有文件。请核对原片与校时设置，或另选目录重新生成。<br>"
  } else if reason.has_prefix("output path contains a link: ") {
    "<strong>输出路径含链接</strong><br>请改用实际目录或普通文件。<br>"
  } else {
    ""
  }
}

///|
fn render_report(
  rows : Array[Json],
  report : String,
  mode~ : DeliveryMode = Create,
  geojson~ : String = "",
) -> String {
  let mut located = 0
  let mut reused = 0
  let mut written = 0
  let table = StringBuilder()
  for index, row in rows {
    let source = text_field(row, "photo")
    let label = text_field(row, "relative")
    let state = text_field(row, "status")
    let planned = state == "planned"
    let ok = state == "located" || planned
    let camera = text_field(row, "camera")
    let action = text_field(row, "delivery")
    let caption = match action {
      "written" => {
        written += 1
        "已补齐"
      }
      "reused" => {
        reused += 1
        "已复用"
      }
      "verified" => "核验通过"
      _ => if planned { "可定位" } else { "已定位" }
    }
    table.write_string(
      "<tr id=\"photo-\{index}\" tabindex=\"-1\" data-status=\"" +
      state +
      "\"" +
      (if action.is_empty() {
        ""
      } else {
        " data-delivery=\"" + html(action) + "\""
      }) +
      (if camera.is_empty() {
        ""
      } else {
        " data-camera=\"" + html(camera) + "\""
      }) +
      "><td class=\"photo\">",
    )
    if ok {
      located += 1
      let jpeg = text_field(row, "jpeg")
      let preview = if jpeg.is_empty() { source } else { jpeg }
      table.write_string(
        "<a class=\"preview\" href=\"" +
        html(report_link(report, preview)) +
        "\"><img loading=\"lazy\" alt=\"\" src=\"" +
        html(report_link(report, preview)) +
        "\"></a>",
      )
    }
    table.write_string(
      "<div><strong title=\"" +
      html(source) +
      "\">" +
      anchor(report, source, label) +
      "</strong>",
    )
    if planned {
      let jpeg = text_field(row, "planned_jpeg")
      let target = if jpeg.is_empty() {
        text_field(row, "planned_sidecar")
      } else {
        jpeg
      }
      table.write_string("<small>计划输出：" + html(target) + "</small>")
    } else if ok {
      let jpeg = text_field(row, "jpeg")
      let (target, caption) = if jpeg.is_empty() {
        (text_field(row, "sidecar"), "打开 XMP")
      } else {
        (jpeg, "打开定位副本")
      }
      table.write_string(anchor(report, target, caption))
    }
    if ok {
      table.write_string(
        "<small><a class=\"map-return\" href=\"#map-title\">返回位置总览</a></small>",
      )
    }
    table.write_string("</div></td>")
    if ok {
      table.write_string(
        "<td><span class=\"status located\">" +
        caption +
        "</span><time>" +
        html(text_field(row, "utc")) +
        "</time>",
      )
      if !camera.is_empty() {
        table.write_string(
          "<small class=\"camera-clock\" data-correction-ms=\"" +
          html(text_field(row, "clock_correction_ms")) +
          "\">相机：" +
          html(camera) +
          "<br>校时前（UTC）：" +
          html(text_field(row, "camera_utc")) +
          "<br>校正：" +
          decimal_field(row, "clock_correction_ms", 1.0) +
          " 毫秒</small>",
        )
        if field(row, "clock_anchors") is Array(pairs) && !pairs.is_empty() {
          table.write_string(
            "<details><summary>\{pairs.length()} 次对时记录</summary>",
          )
          for pair in pairs {
            table.write_string(
              "<small>相机 " +
              html(text_field(pair, "camera_utc")) +
              "<br>实际 " +
              html(text_field(pair, "gps_utc")) +
              "</small>",
            )
          }
          table.write_string("</details>")
        }
      }
      table.write_string("</td>")
      table.write_string(
        "<td class=\"coordinates\" data-label=\"纬度 / 经度 · WGS 84\"><span>" +
        decimal_field(row, "lat", 100000000.0) +
        "°</span><span>" +
        decimal_field(row, "lon", 100000000.0) +
        "°</span>",
      )
      let distance = decimal_field(row, "original_distance_m", 10.0)
      if !distance.is_empty() {
        table.write_string(
          "<small>与原坐标相距 " + html(distance) + " 米</small>",
        )
      }
      table.write_string(
        "</td><td class=\"evidence\" data-label=\"定位依据 · UTC\">",
      )
      let matches = match field(row, "matches") {
        Array(items) => items
        _ => []
      }
      for source in matches {
        let file = text_field(source, "file")
        table.write_string(
          "<p>" +
          anchor(report, file, basename(file)) +
          "<br><span>轨迹 " +
          html(text_field(source, "track")) +
          " · 分段 " +
          html(text_field(source, "segment")) +
          "</span><br><time>" +
          html(text_field(source, "from_utc")) +
          "</time><span>至</span><time>" +
          html(text_field(source, "to_utc")) +
          "</time></p>",
        )
      }
      table.write_string("</td>")
    } else {
      let reason = text_field(row, "reason")
      table.write_string(
        "<td><span class=\"status skipped\">待处理</span></td><td colspan=\"2\" class=\"reason\">" +
        delivery_hint(reason) +
        html(reason) +
        "</td>",
      )
    }
    table.write_string("</tr>")
  }
  let total = rows.length()
  let skipped = total - located
  let (title, caption) = match mode {
    Preview => ("照片定位预览", "可定位")
    Verify => ("成品核验", "核验通过")
    Resume => ("断点续交", "已定位")
    Create => ("照片定位结果", "已定位")
  }
  let success_filter = if mode == Preview { "planned" } else { "located" }
  let counts = if mode == Resume {
    "\{reused} 张已复用 · \{written} 张已补齐"
  } else {
    "\{located} 张\{caption}"
  }
  let success_buttons = if mode == Resume {
    "<button data-filter=\"reused\" aria-pressed=\"false\">已复用 \{reused}</button>" +
    "<button data-filter=\"written\" aria-pressed=\"false\">已补齐 \{written}</button>"
  } else {
    "<button data-filter=\"\{success_filter}\" aria-pressed=\"false\">\{caption} \{located}</button>"
  }
  report_head.replace(old="照片定位结果", new=title) +
  "<header><p class=\"product\">TrailStamp</p><h1>" +
  title +
  "</h1><p class=\"summary\">" +
  "\{total} 张照片 · \{counts} · \{skipped} 张待处理</p>" +
  (match mode {
    Preview =>
      "<p class=\"summary\">预览结果，尚未写出照片或 XMP。</p>"
    Verify =>
      "<p class=\"summary\">已按当前原片、轨迹和校时设置逐字节比对，未改动成品。</p>"
    Resume =>
      "<p class=\"summary\">已有成品逐字节相符后才复用，仅补齐缺失文件。</p>"
    Create => ""
  }) +
  (if geojson.is_empty() {
    ""
  } else {
    "<p class=\"summary\">" +
    anchor(report, geojson, "GeoJSON 地图文件") +
    "</p>"
  }) +
  "</header>" +
  "<nav aria-label=\"筛选照片\"><div class=\"filters\"><button data-filter=\"all\" aria-pressed=\"true\">全部 \{total}</button>" +
  success_buttons +
  "<button data-filter=\"skipped\" aria-pressed=\"false\">待处理 \{skipped}</button></div>" +
  "<label>搜索<input id=\"search\" type=\"search\" placeholder=\"文件名或原因\"></label></nav>" +
  "<main>" +
  render_position_map(rows) +
  "<div class=\"table-scroll\"><table><thead><tr><th>照片</th><th>状态与拍摄时刻 · UTC</th><th>纬度 / 经度 · WGS 84</th><th>定位依据 · UTC</th></tr></thead><tbody>" +
  table.to_string() +
  "</tbody></table></div><p id=\"empty\" hidden>没有符合筛选条件的照片。</p>" +
  "<p id=\"visible\" aria-live=\"polite\"></p></main>" +
  report_tail +
  position_map_script +
  "search.addEventListener('input',filter);filter();fitMap();</script></body></html>"
}

///|
let report_head =
  #|<!doctype html>
  #|<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  #|<title>TrailStamp · 照片定位结果</title>
  #|<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self' file:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'none'; base-uri 'none'">
  #|<style>
  #|*{box-sizing:border-box}body{margin:0;background:#f5f4ef;color:#233a34;font:15px/1.6 "Source Sans 3","Segoe UI","Microsoft YaHei",sans-serif}
  #|header,nav,main{max-width:1440px;margin:auto;padding:0 36px}header{padding-top:40px;padding-bottom:28px}
  #|.product{font-weight:700;letter-spacing:.08em;color:#417566;margin:0 0 8px}h1{font-size:32px;line-height:1.3;margin:0 0 12px;font-weight:650}
  #|.summary{margin:0;color:#536a62}nav{display:flex;justify-content:space-between;align-items:center;gap:20px;padding-bottom:20px;flex-wrap:wrap}
  #|button,input{font:inherit}button{border:1px solid #c8d3ca;padding:7px 18px;background:transparent;color:inherit;cursor:pointer}
  #|button[aria-pressed=true]{background:#245748;color:#fff;border-color:#245748}.filters{display:flex;gap:6px;flex-wrap:wrap}
  #|label{display:flex;align-items:center;gap:12px;color:#536a62}input{padding:7px 12px;border:1px solid #b6c6bc;border-radius:3px;background:white;width:230px}
  #|button:focus-visible,input:focus-visible,a:focus-visible{outline:3px solid #bb7938;outline-offset:3px}
  #|.table-scroll{overflow:auto;border:1px solid #d4dcd5;border-radius:6px;background:#fff}table{width:100%;border-collapse:collapse;text-align:left}
  #|th{background:#edf1eb;color:#476156;font-size:12px;font-weight:600;white-space:nowrap;padding:13px 18px;border-bottom:1px solid #d4dcd5}
  #|td{padding:21px 18px;border-bottom:1px solid #e6eae4;vertical-align:top}tr:last-child td{border-bottom:0}
  #|a{color:#236552;text-underline-offset:3px;text-decoration-thickness:1px}strong{display:block;font-weight:600;margin-bottom:6px;overflow-wrap:anywhere}
  #|.photo{min-width:260px;width:34%}.preview{float:left;display:block;margin:0 16px 8px 0}.preview img{width:112px;height:84px;object-fit:cover;border-radius:4px;background:#f0f0ea}
  #|small{display:block;font-size:11px;line-height:1.5;color:#708177;margin:6px 0;overflow-wrap:anywhere}
  #|.status{display:inline-block;font-size:12px;padding:2px 9px;border-radius:3px;margin-bottom:9px}.located{background:#e4f1e7;color:#206340}.skipped{background:#f7eddc;color:#865b20}
  #|time{display:block;font-size:12px;white-space:nowrap;color:#536a62;font-variant-numeric:tabular-nums}.coordinates{font-size:13px;font-variant-numeric:tabular-nums}
  #|.coordinates>span{display:block}.evidence{font-size:12px;min-width:205px}.evidence p{margin:0 0 12px}.evidence p:last-child{margin:0}.evidence span{color:#708177}
  #|.reason{color:#815e36;font-size:13px;overflow-wrap:anywhere}#visible{font-size:12px;color:#708177;margin-bottom:40px}#empty{padding:28px;text-align:center}
  #|.position-map{margin-bottom:24px;border:1px solid #d4dcd5;border-radius:6px;background:white;overflow:hidden}.map-heading{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;padding:18px 22px}.map-heading h2{font-size:18px;margin:0}.map-heading p{font-size:12px;color:#708177;margin:2px 0 0}.map-controls{display:flex;gap:6px}.map-controls button{padding:5px 12px}.map-frame{position:relative;background:#edf2ec;border-block:1px solid #dce5dc}.map-north{position:absolute;right:18px;top:12px;color:#63786e;font-size:12px;pointer-events:none}
  #|#photo-map{display:block;width:100%;height:340px;touch-action:none;cursor:grab}#photo-map:active{cursor:grabbing}#photo-map:focus-visible{outline:3px solid #bb7938;outline-offset:-3px}.map-pin{cursor:pointer;outline:none}.map-pin circle{fill:#245748;stroke:#fff;stroke-width:2;vector-effect:non-scaling-stroke}.map-pin text{fill:white;font-weight:600;pointer-events:none}.map-pin:hover circle,.map-pin:focus-visible circle{fill:#a2672f;stroke:#744919;stroke-width:3}.map-caption{padding:12px 22px;color:#667a70;font-size:12px}.map-caption p{margin:0 0 3px}#map-count{font-weight:600;color:#345a4a}.map-selection{padding:0 22px 14px;display:flex;gap:14px;align-items:center;font-size:12px}.map-selection:has(button[hidden]){display:none}#map-empty{padding:24px;margin:0;color:#708177}.map-frame #map-empty{position:absolute;inset:0;display:grid;place-content:center}tbody tr:focus{outline:3px solid #bb7938;outline-offset:-3px}
  #|[hidden]{display:none!important}@media(max-width:700px){header,nav,main{padding-left:18px;padding-right:18px}header{padding-top:25px}h1{font-size:26px}
  #|.filters:has([data-filter="written"]){display:grid;width:100%;grid-template-columns:repeat(2,minmax(0,1fr))}
  #|table,tbody{display:block}thead{display:none}tbody tr{display:block;padding:16px;border-bottom:1px solid #d4dcd5}tbody tr:last-child{border-bottom:0}
  #|td{display:block;border:0;padding:8px 0}.photo{display:flow-root;min-width:0;width:100%}.evidence{min-width:0}td[data-label]::before{content:attr(data-label);display:block;font-size:12px;color:#708177;margin-bottom:5px}}
  #|@media(max-width:700px){#photo-map{height:260px}.map-heading,.map-caption{padding-left:14px;padding-right:14px}.map-controls button{padding:5px 10px}.map-selection{padding-left:14px;padding-right:14px}}
  #|</style></head><body>

///|
let report_tail =
  #|<script>
  #|const rows=[...document.querySelectorAll('tbody tr')], search=document.getElementById('search');
  #|let selected='all',picked=null;
  #|function filter(){
  #|  const query=search.value.trim().toLocaleLowerCase();let visible=0;
  #|  for(const [i,row] of rows.entries()){row.hidden=!(selected==='all'||row.dataset.status===selected||row.dataset.delivery===selected)||!row.textContent.toLocaleLowerCase().includes(query)||(picked!==null&&!picked.has(String(i)));if(!row.hidden)visible++;}
  #|  document.getElementById('visible').textContent='显示 '+visible+' / '+rows.length+' 张照片';
  #|  document.getElementById('empty').hidden=visible!==0;
  #|  updateMap();
  #|  // WebKit can retain the old scroll offset after the filtered page shrinks.
  #|  // Settle it now, before a subsequent pointer press is hit-tested.
  #|  const maxScroll=Math.max(0,document.documentElement.scrollHeight-innerHeight);
  #|  if(scrollY>maxScroll)scrollTo(scrollX,maxScroll);
  #|}
  #|// Keep typing focus while using report controls. WebKit can clamp the page
  #|// scroll on input blur and move a button between pointerdown and pointerup.
  #|for(const button of document.querySelectorAll('button'))button.addEventListener('pointerdown',event=>{
  #|  if(event.button===0&&document.activeElement===search)event.preventDefault();
  #|});
  #|for(const button of document.querySelectorAll('[data-filter]'))button.addEventListener('click',()=>{
  #|  selected=button.dataset.filter;for(const b of document.querySelectorAll('[data-filter]'))b.setAttribute('aria-pressed',String(b===button));filter();
  #|});
  #|for(const img of document.images)img.addEventListener('error',()=>img.hidden=true);

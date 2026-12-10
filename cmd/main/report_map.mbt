///|
priv struct PhotoPosition {
  lat : Double
  lon : Double
  rows : Array[Int32]
  names : Array[String]
}

///|
fn photo_positions(rows : Array[Json]) -> Array[PhotoPosition] {
  let points : Array[PhotoPosition] = []
  let keys : Map[String, Int32] = Map([])
  for index, row in rows {
    let status = text_field(row, "status")
    if status != "located" && status != "planned" {
      continue
    }
    guard field(row, "lat") is Number(lat, ..) &&
      field(row, "lon") is Number(original_lon, ..) &&
      lat.is_finite() &&
      original_lon.is_finite() &&
      lat.abs() <= 90.0 &&
      original_lon.abs() <= 180.0 else {
      continue
    }
    let lon = if lat.abs() == 90.0 {
      0.0
    } else if original_lon == 180.0 {
      -180.0
    } else if original_lon == 0.0 {
      0.0
    } else {
      original_lon
    }
    let lat = if lat == 0.0 { 0.0 } else { lat }
    let key = lat.to_string() + ":" + lon.to_string()
    match keys.get(key) {
      Some(existing) => {
        points[existing].rows.push(index)
        points[existing].names.push(text_field(row, "relative"))
      }
      None => {
        keys[key] = points.length()
        points.push({
          lat,
          lon,
          rows: [index],
          names: [text_field(row, "relative")],
        })
      }
    }
  }
  points
}

///|
// Cut the longitude circle at its largest empty arc. A trip crossing 180 degrees
// then occupies its short span instead of almost the entire globe.
fn longitude_start(points : Array[PhotoPosition]) -> Double {
  let longitudes = points.map(p => p.lon)
  longitudes.sort()
  let mut start = longitudes[0]
  let mut largest = longitudes[0] + 360.0 - longitudes[longitudes.length() - 1]
  for i in 1..<longitudes.length() {
    let gap = longitudes[i] - longitudes[i - 1]
    if gap > largest {
      largest = gap
      start = longitudes[i]
    }
  }
  start
}

///|
fn render_position_map(rows : Array[Json]) -> String {
  let points = photo_positions(rows)
  let heading = "<section class=\"position-map\" aria-labelledby=\"map-title\"><div class=\"map-heading\"><div><h2 id=\"map-title\">拍摄位置总览</h2><p>离线经纬度示意 · WGS 84</p></div>"
  if points.is_empty() {
    return heading +
      "</div><p id=\"map-empty\">没有可定位的照片，请查看下方待处理原因。</p></section>"
  }
  let start = longitude_start(points)
  let mut bottom = points[0].lat
  let mut top = bottom
  let mut east = start
  for point in points {
    bottom = @cmp.minimum(bottom, point.lat)
    top = @cmp.maximum(top, point.lat)
    east = @cmp.maximum(
      east,
      if point.lon < start {
        point.lon + 360.0
      } else {
        point.lon
      },
    )
  }
  let centre_lat = (top + bottom) / 2.0
  let aspect = @cmp.maximum(0.01, @math.cos(centre_lat * @math.PI / 180.0))
  let width = @cmp.maximum(0.0001, (east - start) * aspect)
  let height = @cmp.maximum(0.0001, top - bottom)
  // Tiny geographic units can pass layout checks but lose glyphs during raster
  // painting. Keep SVG coordinates near ordinary drawing units at every scale.
  let scale = 1000.0 / @cmp.maximum(width, height)
  let width = width * scale
  let height = height * scale
  let padding = 150.0
  let radius = 14.0
  let out = StringBuilder()
  out.write_string(heading + map_controls)
  out.write_string(
    "<div class=\"map-frame\"><span class=\"map-north\" aria-hidden=\"true\">北 ↑</span><svg id=\"photo-map\" role=\"group\" tabindex=\"0\" aria-label=\"照片拍摄位置，可用加减键缩放、方向键平移、0键显示全部\" data-longitude-span=\"\{east - start}\" viewBox=\"\{-padding} \{-padding} \{width + 2.0 * padding} \{height + 2.0 * padding}\" xmlns=\"http://www.w3.org/2000/svg\">",
  )
  for point in points {
    let lon = if point.lon < start { point.lon + 360.0 } else { point.lon }
    let x = (lon - start) * aspect
    let y = top - point.lat
    let ids = point.rows.map(i => i.to_string()).join(",")
    let label = point.rows.length().to_string() +
      " 张照片：" +
      point.names.join("、")
    out.write_string(
      "<a class=\"map-pin\" href=\"#photo-\{point.rows[0]}\" data-rows=\"\{ids}\" data-lat=\"\{point.lat}\" data-lon=\"\{point.lon}\" data-x=\"\{x}\" data-y=\"\{y}\" data-plot-x=\"\{x * scale}\" data-plot-y=\"\{y * scale}\" aria-label=\"" +
      html(label) +
      "\" transform=\"translate(\{x * scale} \{y * scale})\"><title>" +
      html(label) +
      " · \{point.lat}°, \{point.lon}°</title><circle r=\"\{radius}\"/><text text-anchor=\"middle\" dominant-baseline=\"central\" font-size=\"\{radius}\">\{point.rows.length()}</text></a>",
    )
  }
  out.write_string(
    "</svg><p id=\"map-empty\" hidden>当前筛选中没有可定位照片。</p></div><div class=\"map-caption\"><p id=\"map-count\" aria-live=\"polite\"></p><p>点上数字为照片张数。点击查看照片；拖动平移，使用 + / − 缩放，0 显示全部。</p><p>位置示意不含地形与道路底图。</p></div><div class=\"map-selection\"><span id=\"map-selection\" aria-live=\"polite\"></span><button id=\"map-clear\" hidden>清除位置选择</button></div></section>",
  )
  out.to_string()
}

///|
let map_controls =
  #|<div class="map-controls" role="group" aria-label="位置视图控制"><button id="map-zoom-in" aria-label="放大位置视图">＋</button><button id="map-zoom-out" aria-label="缩小位置视图">−</button><button id="map-fit">显示全部位置</button></div></div>

///|
let position_map_script =
  #|const map=document.getElementById('photo-map'), pins=[...document.querySelectorAll('.map-pin')];
  #|let view=null,home=null,drag=null;
  #|function paintMap(){
  #|  if(!map||!view)return;map.setAttribute('viewBox',[view.x,view.y,view.w,view.h].join(' '));
  #|  const matrix=map.getScreenCTM();if(!matrix||!matrix.a)return;
  #|  const unit=1/Math.abs(matrix.a);
  #|  for(const pin of pins){pin.querySelector('circle').setAttribute('r',14*unit);pin.querySelector('text').setAttribute('font-size',12*unit);}
  #|}
  #|function fitMap(){
  #|  if(!map)return;const visible=pins.filter(p=>!p.hasAttribute('hidden'));if(!visible.length)return;
  #|  let x=Infinity,y=Infinity,right=-Infinity,bottom=-Infinity;
  #|  for(const pin of visible){const px=Number(pin.dataset.plotX),py=Number(pin.dataset.plotY);x=Math.min(x,px);y=Math.min(y,py);right=Math.max(right,px);bottom=Math.max(bottom,py);}const dx=right-x,dy=bottom-y;
  #|  const box=map.getBoundingClientRect(),aspect=box.width/Math.max(1,box.height);
  #|  const w=Math.max(dx,dy*aspect,100)*1.35,h=w/aspect;
  #|  view={x:x+dx/2-w/2,y:y+dy/2-h/2,w,h};home={...view};paintMap();
  #|}
  #|function updateMap(){
  #|  if(!map)return;let photos=0,locations=0;
  #|  for(const pin of pins){const ids=pin.dataset.rows.split(',').filter(id=>!rows[Number(id)].hidden);pin.toggleAttribute('hidden',ids.length===0);pin.querySelector('text').textContent=ids.length;
  #|    if(ids.length){photos+=ids.length;locations++;const label=ids.length+' 张照片：'+ids.map(id=>rows[Number(id)].querySelector('strong').textContent).join('、');pin.setAttribute('aria-label',label);pin.querySelector('title').textContent=label+' · '+pin.dataset.lat+'°, '+pin.dataset.lon+'°';}}
  #|  document.getElementById('map-count').textContent=photos+' 张照片 · '+locations+' 个位置';
  #|  document.getElementById('map-empty').hidden=photos!==0;map.style.visibility=photos?'visible':'hidden';
  #|  document.getElementById('map-clear').hidden=picked===null;
  #|  document.getElementById('map-selection').textContent=picked===null?'':'已选择一个拍摄位置';
  #|}
  #|function zoomMap(factor){
  #|  if(!view||!home)return;const w=Math.max(home.w/128,Math.min(home.w*16,view.w*factor)),h=w*view.h/view.w;
  #|  view={x:view.x+(view.w-w)/2,y:view.y+(view.h-h)/2,w,h};paintMap();
  #|}
  #|if(map){
  #|  document.getElementById('map-zoom-in').addEventListener('click',()=>zoomMap(.5));
  #|  document.getElementById('map-zoom-out').addEventListener('click',()=>zoomMap(2));
  #|  document.getElementById('map-fit').addEventListener('click',fitMap);
  #|  document.getElementById('map-clear').addEventListener('click',()=>{picked=null;filter();fitMap();});
  #|  for(const pin of pins)pin.addEventListener('click',event=>{
  #|    event.preventDefault();picked=new Set(pin.dataset.rows.split(','));filter();
  #|    const row=rows.find((r,i)=>picked.has(String(i))&&!r.hidden);if(row){row.scrollIntoView({block:'center'});row.focus({preventScroll:true});}
  #|  });
  #|  map.addEventListener('keydown',event=>{
  #|    if(event.target!==map||!view)return;
  #|    if(event.key==='+'||event.key==='=')zoomMap(.5);else if(event.key==='-')zoomMap(2);else if(event.key==='0')fitMap();
  #|    else if(event.key==='ArrowLeft'){view.x-=view.w*.15;paintMap();}else if(event.key==='ArrowRight'){view.x+=view.w*.15;paintMap();}
  #|    else if(event.key==='ArrowUp'){view.y-=view.h*.15;paintMap();}else if(event.key==='ArrowDown'){view.y+=view.h*.15;paintMap();}else return;event.preventDefault();
  #|  });
  #|  map.addEventListener('pointerdown',event=>{
  #|    if(event.button!==0||event.target.closest('.map-pin')||!view||drag)return;
  #|    drag={id:event.pointerId,x:event.clientX,y:event.clientY,view:{...view},inverse:map.getScreenCTM().inverse()};map.setPointerCapture(event.pointerId);event.preventDefault();
  #|  });
  #|  map.addEventListener('pointermove',event=>{
  #|    if(!drag||drag.id!==event.pointerId)return;
  #|    const a=new DOMPoint(drag.x,drag.y).matrixTransform(drag.inverse),b=new DOMPoint(event.clientX,event.clientY).matrixTransform(drag.inverse);
  #|    view={...drag.view,x:drag.view.x-(b.x-a.x),y:drag.view.y-(b.y-a.y)};paintMap();
  #|  });
  #|  function stopDrag(event){if(drag&&drag.id===event.pointerId){drag=null;if(map.hasPointerCapture(event.pointerId))map.releasePointerCapture(event.pointerId);}}
  #|  map.addEventListener('pointerup',stopDrag);map.addEventListener('pointercancel',stopDrag);map.addEventListener('lostpointercapture',()=>drag=null);
  #|  new ResizeObserver(()=>fitMap()).observe(map);
  #|}

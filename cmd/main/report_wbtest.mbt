///|
test "camera filenames and parser messages are escaped as report content" {
  let name = "trip/<script>alert('camera')</script>&\".jpg"
  let page = render_report(
    [
      {
        "photo": name,
        "relative": name,
        "status": "skipped",
        "reason": "<img src=x onerror=alert(1)>",
      },
    ],
    "index.html",
  )
  assert_true(!page.contains("<script>alert"))
  assert_true(!page.contains("<img src=x"))
  assert_true(page.contains("&lt;script&gt;"))
  assert_true(page.contains("&amp;&quot;.jpg"))
  assert_true(page.contains("1 张照片 · 0 张已定位 · 1 张待处理"))
}

///|
test "verification can report a completely missing delivery" {
  let page = render_report(
    [{ "status": "skipped", "reason": "output missing: <lost>.jpg" }],
    "check.html",
    mode=Verify,
  )
  assert_true(page.contains("成品核验"))
  assert_true(page.contains("0 张核验通过 · 1 张待处理"))
  assert_true(page.contains("成品缺失"))
  assert_true(page.contains("&lt;lost&gt;.jpg"))
}

///|
test "date line aliases and polar longitudes share a photo location" {
  let page = render_report(
    [
      { "status": "planned", "lat": 0, "lon": -180 },
      { "status": "planned", "lat": 0, "lon": 180 },
      { "status": "planned", "lat": 90, "lon": -120 },
      { "status": "planned", "lat": 90, "lon": 150 },
    ],
    "index.html",
  )
  assert_true(page.contains("data-rows=\"0,1\""))
  assert_true(page.contains("data-rows=\"2,3\""))
}

///|
test "map names stay text and skipped photos have no markers" {
  let page = render_report(
    [
      {
        "status": "planned",
        "lat": 35,
        "lon": 140,
        "relative": "<script>bad</script>\"&",
      },
      { "status": "skipped", "lat": 35, "lon": 140, "relative": "bad.jpg" },
    ],
    "index.html",
  )
  assert_true(page.contains("data-rows=\"0\""))
  assert_true(!page.contains("data-rows=\"0,1\""))
  assert_true(!page.contains("<script>bad</script>"))
  assert_true(page.contains("&lt;script&gt;bad&lt;/script&gt;&quot;&amp;"))
}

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

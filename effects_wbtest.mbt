///|
/// An effect as a cut writes one.
fn j_effect(schema : String) -> Json {
  j_obj({
    "OTIO_SCHEMA": Json(schema),
    "effect_name": Json("look"),
    "metadata": j_empty(),
  })
}

///|
/// A copy of an item carrying these effects.
fn j_carrying(item : Json, effects : Array[Json]) -> Json raise ReconformError {
  let fields = object(item, "item").copy()
  fields["effects"] = Json::array(effects)
  Json::object(fields)
}

///|
test "a plain effect is read, and an effect that changes timing is refused" {
  let rate = Rate::whole(24)
  let url = "file:///shoot/A.mov"
  let plain = j_timeline(
    j_track([
      j_carrying(j_clip(url, 0L, 10L, rate), [j_effect("Effect.1")]),
    ], []),
  )
  let cut = read_otio(plain, track_index=0, fps=rate)
  assert_eq(cut.duration(), 10L)
  let reports = plan(cut, cut, [j_note("n", "a look", 0, 4)])
  assert_eq(j_kinds(reports[0]), ["unique"])
  let written = with_markers(plain, track_index=0, fps=rate, resolve(reports, []))
  // The look is handed back with the cut, not read and dropped.
  assert_eq(
    j_at(j_children(written)[0], ["effects"]).stringify(),
    Json::array([j_effect("Effect.1")]).stringify(),
  )
  // A look on the track itself is read too.
  let track_look = j_timeline(
    j_carrying(j_track([j_clip(url, 0L, 10L, rate)], []), [j_effect("Effect.1")]),
  )
  assert_eq(read_otio(track_look, track_index=0, fps=rate).duration(), 10L)
  // A time warp and a freeze frame change when frames fall; both refused,
  // on a child and on the track.
  for schema in ["LinearTimeWarp.1", "FreezeFrame.1", "TimeEffect.1"] {
    let warped = j_timeline(
      j_track([j_carrying(j_clip(url, 0L, 10L, rate), [j_effect(schema)])], []),
    )
    assert_eq(
      j_message(warped),
      "track child 0: effects that change timing are outside the supported format",
    )
    let on_track = j_timeline(
      j_carrying(j_track([j_clip(url, 0L, 10L, rate)], []), [j_effect(schema)]),
    )
    assert_eq(
      j_message(on_track),
      "selected track: effects that change timing are outside the supported format",
    )
  }
  // An effect that is not an object is refused where it lies.
  let odd = j_timeline(
    j_track([j_carrying(j_clip(url, 0L, 10L, rate), [Json("Effect.1")])], []),
  )
  assert_eq(j_message(odd), "track child 0.effects[0]: expected an object")
  // A shot the cut turned off is not rendered, so its effects are not read
  // either; the shot is still reported as disabled.
  let off = object(
    j_carrying(j_clip(url, 0L, 10L, rate), [j_effect("LinearTimeWarp.1")]),
    "clip",
  ).copy()
  off["enabled"] = Json::boolean(false)
  let muted = j_timeline(j_track([Json::object(off)], []))
  let cut = read_otio(muted, track_index=0, fps=rate)
  assert_eq(cut.duration(), 10L)
  assert_eq(
    j_kinds(plan(cut, cut, [j_note("t", "a turned-off warp", 0, 10)])[0]),
    ["disabled"],
  )
}

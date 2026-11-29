///|
/// A copy of a track with a source_range window on it.
fn j_windowed(track : Json, start : Int64, duration : Int64, rate : Rate) -> Json raise ReconformError {
  let fields = object(track, "track").copy()
  fields["source_range"] = j_range(start, duration, rate)
  Json::object(fields)
}

///|
test "a trimmed track shows its window, and black where the window leaves the children" {
  let rate = Rate::whole(24)
  let url = "file:///shoot/A.mov"
  // Ten frames of A, seen through [3, 7): four frames of A[3,7).
  let cut = read_otio(
    j_timeline(j_windowed(j_track([j_clip(url, 0L, 10L, rate)], []), 3L, 4L, rate)),
    track_index=0,
    fps=rate,
  )
  assert_eq(cut.duration(), 4L)
  let reports = plan(cut, cut, [j_note("all", "the whole window", 0, 4)])
  assert_eq(j_kinds(reports[0]), ["unique"])
  assert_eq(reports[0].pieces[0].source.unwrap().start, 3L)
  assert_eq(reports[0].pieces[0].source.unwrap().stop, 7L)
  // The same ten frames seen through [-2, 6): two frames of black, then A[0,6).
  let lead = read_otio(
    j_timeline(j_windowed(j_track([j_clip(url, 0L, 10L, rate)], []), -2L, 8L, rate)),
    track_index=0,
    fps=rate,
  )
  assert_eq(lead.duration(), 8L)
  let reports = plan(lead, lead, [j_note("all", "black then A", 0, 8)])
  assert_eq(j_kinds(reports[0]), ["gap", "unique"])
  assert_eq(reports[0].pieces[0].old.unwrap().stop, 2L)
  assert_eq(reports[0].pieces[1].source.unwrap().start, 0L)
  assert_eq(reports[0].pieces[1].source.unwrap().stop, 6L)
  // A window over a gap and into a clip: [1, 12) of black, black, A[0,10).
  let over = read_otio(
    j_timeline(
      j_windowed(
        j_track([j_gap(3L, rate), j_clip(url, 0L, 10L, rate)], []),
        1L,
        11L,
        rate,
      ),
    ),
    track_index=0,
    fps=rate,
  )
  assert_eq(over.duration(), 11L)
  let reports = plan(over, over, [j_note("all", "gap and A", 0, 11)])
  assert_eq(j_kinds(reports[0]), ["gap", "unique"])
  assert_eq(
    reports[0].pieces.map(piece => (piece.old.unwrap().start, piece.old.unwrap().stop)),
    [(0L, 2L), (2L, 11L)],
  )
  // A window entirely after the children is all black; a window of no
  // length is an empty cut.
  let after = read_otio(
    j_timeline(j_windowed(j_track([j_clip(url, 0L, 10L, rate)], []), 12L, 4L, rate)),
    track_index=0,
    fps=rate,
  )
  assert_eq(after.duration(), 4L)
  assert_eq(j_kinds(plan(after, after, [j_note("all", "black", 0, 4)])[0]), ["gap"])
  let empty = read_otio(
    j_timeline(j_windowed(j_track([j_clip(url, 0L, 10L, rate)], []), 5L, 0L, rate)),
    track_index=0,
    fps=rate,
  )
  assert_eq(empty.duration(), 0L)
}

///|
test "a window keeps the export as it found it, and its times are exact integers" {
  let rate = Rate::whole(24)
  let url = "file:///shoot/A.mov"
  let old_cut = read_otio(
    j_timeline(
      j_windowed(
        j_track([j_clip(url, 0L, 10L, rate), j_gap(2L, rate)], []),
        2L,
        6L,
        rate,
      ),
    ),
    track_index=0,
    fps=rate,
  )
  let fresh_doc = j_timeline(
    j_windowed(j_track([j_clip(url, 2L, 8L, rate)], []), 0L, 8L, rate),
  )
  let fresh = read_otio(fresh_doc, track_index=0, fps=rate)
  let reports = plan(old_cut, fresh, [
    j_note("a", "A[2,6)", 0, 4),
    j_note("tail", "A[6,8)", 4, 6),
  ])
  let resolution = resolve(reports, [])
  assert_eq(resolution.transfers.map(t => t.note_id), ["a", "tail"])
  let written = with_markers(fresh_doc, track_index=0, fps=rate, resolution)
  assert_eq(j_markers(written).length(), 2)
  // The window itself is untouched, and each marker sits where its footage
  // is in the new cut: A[2,10) shown from the start of the window.
  let written_track = object(
    array(j_at(written, ["tracks", "children"]), "tracks")[0],
    "track",
  )
  let fresh_track = object(
    array(j_at(fresh_doc, ["tracks", "children"]), "tracks")[0],
    "track",
  )
  assert_eq(
    written_track.get("source_range").unwrap().stringify(),
    fresh_track.get("source_range").unwrap().stringify(),
  )
  assert_eq(
    j_markers(written).map(marker =>
      j_at(marker, ["marked_range", "start_time", "value"]).stringify()
    ),
    ["0", "4"],
  )
}

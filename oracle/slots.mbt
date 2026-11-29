///|
/// One child of a track as the oracle reads it: where it lies on the track
/// and, if it has footage, which footage and from which frame.
#derive(Eq, Debug)
pub(all) struct Slot {
  child : Int32
  from : Int64
  stop : Int64
  media : String?
  first : Int64?
  why : String?
}

///|
fn schema_of(value : Json) -> String {
  text(entry(value, "OTIO_SCHEMA"))
}

///|
fn length_of(range : Json) -> Int64 {
  whole(entry(entry(range, "duration"), "value"))
}

///|
fn first_of(range : Json) -> Int64 {
  whole(entry(entry(range, "start_time"), "value"))
}

///|
/// The slot that came from the child with this index. A window copies a
/// slot's child index through, while its place in the array may move.
fn slot_for(laid : Array[Slot], child : Int32) -> Slot {
  for slot in laid {
    if slot.child == child {
      return slot
    }
  }
  abort("oracle: no child " + child.to_string())
}

///|
/// Whether a child of a track is turned off. A gap has nothing to show
/// either way, so only a shot with content can be disabled.
fn is_turned_off(item : Json) -> Bool {
  match item {
    Object(fields) => fields.get("enabled") is Some(False)
    _ => false
  }
}

///|
/// Read a track straight from its document. Nothing is validated: the
/// documents are ones the generator built or the tool wrote, and the point
/// is to reach their layout by the shortest way there is, not by the tool's.
pub fn slots(document : Json, index : Int32) -> Array[Slot] {
  let track = track_of_document(document, index)
  let result = []
  let mut at = 0L
  for child, item in items(entry(track, "children")) {
    let schema = schema_of(item)
    // A shot turned off keeps its place and its length, and shows nothing:
    // its media, even where it names none, is never read.
    let off = is_turned_off(item) && schema != "Gap.1"
    let (media, first, why, length) = if schema == "Gap.1" {
      (None, None, None, length_of(entry(item, "source_range")))
    } else if schema == "Transition.1" {
      (
        None,
        None,
        Some("transition"),
        whole(entry(entry(item, "in_offset"), "value")) +
        whole(entry(entry(item, "out_offset"), "value")),
      )
    } else if schema == "Stack.1" {
      (None, None, Some("nested"), length_of(entry(item, "source_range")))
    } else if off {
      let reference = if schema == "Clip.1" {
        entry(item, "media_reference")
      } else {
        let key = text(entry(item, "active_media_reference_key"))
        entry(entry(item, "media_references"), key)
      }
      let own = entry(item, "source_range")
      let range = if own is Null { entry(reference, "available_range") } else { own }
      (None, None, Some("disabled"), length_of(range))
    } else {
      let reference = if schema == "Clip.1" {
        entry(item, "media_reference")
      } else {
        let key = text(entry(item, "active_media_reference_key"))
        entry(entry(item, "media_references"), key)
      }
      if reference is Object(_) && schema_of(reference) == "ExternalReference.1" {
        // A clip without a source range uses as much of its media as there is.
        let own = entry(item, "source_range")
        let range = if own is Null { entry(reference, "available_range") } else { own }
        (
          Some(text(entry(reference, "target_url"))),
          Some(first_of(range)),
          None,
          length_of(range),
        )
      } else {
        (None, None, Some("offline"), length_of(entry(item, "source_range")))
      }
    }
    let why = if off { Some("disabled") } else { why }
    result.push({ child, from: at, stop: at + length, media, first, why })
    at = at + length
  }
  match window_of(track) {
    None => result
    Some(window) => clipped_slots(result, window)
  }
}

///|
/// The window a track shows of its children, if it is trimmed at all.
fn window_of(track : Json) -> @tool.Span? {
  // A track may leave the member out altogether; that is no window.
  guard track is Object(fields) else { return None }
  match fields.get("source_range") {
    None | Some(Null) => None
    Some(range) =>
      Some({
        start: first_of(range),
        stop: first_of(range) + length_of(range),
      })
  }
}

///|
/// The same track seen through a window: each slot clipped to it, and a
/// slot with no child where the window reaches outside the children. A
/// child index of -1 means that black; it is never a candidate.
fn clipped_slots(laid : Array[Slot], window : @tool.Span) -> Array[Slot] {
  let out = []
  let mut placed = 0L
  let mut cursor = window.start
  for slot in laid {
    let lo = if slot.from > window.start { slot.from } else { window.start }
    let hi = if slot.stop < window.stop { slot.stop } else { window.stop }
    if lo < hi {
      if lo > cursor {
        out.push({
          child: -1,
          from: placed,
          stop: placed + (lo - cursor),
          media: None,
          first: None,
          why: None,
        })
        placed = placed + (lo - cursor)
      }
      let shift = lo - slot.from
      out.push({
        child: slot.child,
        from: placed,
        stop: placed + (hi - lo),
        media: slot.media,
        first: match slot.first {
          Some(first) => Some(first + shift)
          None => None
        },
        why: slot.why,
      })
      placed = placed + (hi - lo)
      cursor = hi
    }
  }
  if window.stop > cursor {
    out.push({
      child: -1,
      from: placed,
      stop: placed + (window.stop - cursor),
      media: None,
      first: None,
      why: None,
    })
  }
  out
}

///|
/// How long a track is, by the oracle's own reading.
pub fn duration_of(laid : Array[Slot]) -> Int64 {
  let mut total = 0L
  for slot in laid {
    total = total + slot.stop - slot.from
  }
  total
}

///|
/// Every frame of a track in order: which child it lies on, and which frame
/// of which footage it shows when it shows one.
pub fn frames(laid : Array[Slot]) -> Array[(Int32, String?, Int64?)] {
  let result = []
  for slot in laid {
    for offset = 0L; offset < slot.stop - slot.from; offset = offset + 1L {
      result.push((
        slot.child,
        slot.media,
        match slot.first {
          Some(first) => Some(first + offset)
          None => None
        },
      ))
    }
  }
  result
}

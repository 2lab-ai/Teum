use unicode_segmentation::UnicodeSegmentation;
pub const GOALS: [i32; 8] = [7, 30, 50, 100, 200, 365, 500, 1000];
const LIGHT: i32 = 50;
const MEDIUM: i32 = 150;

#[no_mangle]
pub extern "C" fn teum_day_slot(hour: i32, minute: i32, width: i32) -> i32 {
    if !(0..24).contains(&hour) || !(0..60).contains(&minute) || width <= 0 || 1440 % width != 0 {
        return -1;
    }
    (hour * 60 + minute) / width
}
#[no_mangle]
pub extern "C" fn teum_weekday_index(day: i32, first: i32) -> i32 {
    (day.rem_euclid(7) - first.rem_euclid(7)).rem_euclid(7)
}
#[no_mangle]
pub extern "C" fn teum_days_in_year(y: i32) -> i32 {
    if y % 400 == 0 || y % 4 == 0 && y % 100 != 0 {
        366
    } else {
        365
    }
}
#[no_mangle]
pub extern "C" fn teum_days_in_month(y: i32, m: i32) -> i32 {
    match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => teum_days_in_year(y) - 337,
        _ => 0,
    }
}
#[no_mangle]
pub extern "C" fn teum_day_of_year(y: i32, m: i32, d: i32) -> i32 {
    if d < 1 || d > teum_days_in_month(y, m) {
        return 0;
    }
    d + (1..m)
        .map(|month| teum_days_in_month(y, month))
        .sum::<i32>()
}
#[no_mangle]
pub extern "C" fn teum_epoch_day(y: i32, m: i32, d: i32) -> i32 {
    let ordinal = teum_day_of_year(y, m, d);
    if ordinal == 0 {
        return i32::MIN;
    }
    let prev = i64::from(y) - 1;
    let days = prev * 365 + prev.div_euclid(4) - prev.div_euclid(100)
        + prev.div_euclid(400)
        + ordinal as i64
        - 719163;
    i32::try_from(days).unwrap_or(i32::MIN)
}
#[no_mangle]
pub extern "C" fn teum_dday(today: i32, target: i32) -> i32 {
    target.saturating_sub(today)
}
pub fn count(s: &str) -> i32 {
    let trimmed = s.trim_matches(|c: char| c.is_whitespace() || c == '\u{200b}');
    trimmed.graphemes(true).count().min(i32::MAX as usize) as i32
}
/// # Safety
/// ptr points to len readable bytes for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn teum_note_chars(ptr: *const u8, len: usize) -> i32 {
    if ptr.is_null() || len == 0 {
        return 0;
    }
    std::str::from_utf8(std::slice::from_raw_parts(ptr, len))
        .map(count)
        .unwrap_or(0)
}
#[no_mangle]
pub extern "C" fn teum_note_visible(chars: i32, audio: i32, media: i32, deleted: i32) -> i32 {
    (deleted == 0 && (chars > 0 || audio > 0 || media > 0)) as i32
}
#[no_mangle]
pub extern "C" fn teum_intensity(chars: i32) -> i32 {
    match chars {
        ..=0 => 0,
        1..=LIGHT => 1,
        51..=MEDIUM => 2,
        _ => 3,
    }
}
#[no_mangle]
pub extern "C" fn teum_intensity_max(level: i32) -> i32 {
    match level {
        1 => LIGHT,
        2 => MEDIUM,
        _ => 0,
    }
}
#[no_mangle]
pub extern "C" fn teum_alarm_valid(h: i32, m: i32, mask: i32) -> i32 {
    ((0..24).contains(&h) && (0..60).contains(&m) && (1..128).contains(&mask)) as i32
}
#[no_mangle]
pub extern "C" fn teum_alarm_evening(h: i32) -> i32 {
    (h >= 15) as i32
}
#[no_mangle]
pub extern "C" fn teum_trash_days() -> i32 {
    30
}
#[no_mangle]
pub extern "C" fn teum_should_purge(deleted: f64, now: f64) -> i32 {
    (deleted < now - (teum_trash_days() as f64) * 86400.) as i32
}
#[no_mangle]
pub extern "C" fn teum_milestone(index: i32) -> i32 {
    GOALS.get(index as usize).copied().unwrap_or_default()
}
pub fn streak(mut days: Vec<i32>, today: i32) -> [i32; 10] {
    days.sort_unstable();
    days.dedup();
    let mut out = [i32::MIN; 10];
    out[0] = 0;
    out[1] = 0;
    let mut prev = None;
    let mut run = 0;
    for day in days {
        run = if prev == day.checked_sub(1) {
            run + 1
        } else {
            1
        };
        if day == today || Some(day) == today.checked_sub(1) {
            out[0] = run;
        }
        out[1] = out[1].max(run);
        if let Ok(i) = GOALS.binary_search(&run) {
            if out[2 + i] == i32::MIN {
                out[2 + i] = day;
            }
        }
        prev = Some(day);
    }
    out
}
/// # Safety
/// days is readable for n integers. out has room for ten writable integers.
#[no_mangle]
pub unsafe extern "C" fn teum_streak(days: *const i32, n: usize, today: i32, out: *mut i32) {
    if out.is_null() {
        return;
    }
    let ds = if days.is_null() || n == 0 {
        vec![]
    } else {
        std::slice::from_raw_parts(days, n).to_vec()
    };
    let result = streak(ds, today);
    std::ptr::copy_nonoverlapping(result.as_ptr(), out, 10);
}

#[no_mangle]
pub extern "C" fn teum_join(
    a: i32,
    b: i32,
    limit: i32,
    gap: f64,
    max_gap: f64,
    same_day: i32,
    media: i32,
) -> i32 {
    (a <= limit && b <= limit && gap.abs() <= max_gap && same_day != 0 && media == 0) as i32
}
#[no_mangle]
pub extern "C" fn teum_matches(
    stamp: i64,
    from: i64,
    to: i64,
    n: i32,
    min: i32,
    max: i32,
    weekday: i32,
    mask: i32,
) -> i32 {
    ((from..=to).contains(&stamp)
        && (min..=max).contains(&n)
        && (1..=7).contains(&weekday)
        && (mask == 0 || mask & (1 << (weekday - 1)) != 0)) as i32
}
/// # Safety
/// Both pointers hold at least the corresponding number of readable bytes.
#[no_mangle]
pub unsafe extern "C" fn teum_contains(
    text: *const u8,
    len: usize,
    query: *const u8,
    qlen: usize,
) -> i32 {
    if qlen == 0 {
        return 1;
    }
    if text.is_null() || query.is_null() {
        return 0;
    }
    let text = std::str::from_utf8(std::slice::from_raw_parts(text, len));
    let query = std::str::from_utf8(std::slice::from_raw_parts(query, qlen));
    match (text, query) {
        (Ok(s), Ok(q)) => s.to_lowercase().contains(&q.to_lowercase()) as i32,
        _ => 0,
    }
}

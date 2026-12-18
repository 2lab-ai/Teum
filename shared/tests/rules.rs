use teum::*;

#[test]
fn gregorian_cycle_is_contiguous_and_epoch_is_correct() {
    assert_eq!(teum_epoch_day(1970, 1, 1), 0);
    assert_eq!(teum_epoch_day(1969, 12, 31), -1);
    assert_eq!(teum_days_in_month(1900, 2), 28);
    assert_eq!(teum_days_in_month(2000, 2), 29);
    assert_eq!(teum_epoch_day(2026, 2, 29), i32::MIN);
    let mut cursor = teum_epoch_day(1800, 1, 1);
    let start = cursor;
    for y in 1800..2200 {
        let jan = cursor;
        for m in 1..=12 {
            for d in 1..=teum_days_in_month(y, m) {
                assert_eq!(teum_epoch_day(y, m, d), cursor);
                assert_eq!(teum_day_of_year(y, m, d), cursor - jan + 1);
                cursor += 1;
            }
        }
        assert_eq!(cursor - jan, teum_days_in_year(y));
    }
    assert_eq!(cursor - start, 146097);
}
#[test]
fn grid_buckets_and_alarm_bounds() {
    for minute in 0..1440 {
        assert_eq!(teum_day_slot(minute / 60, minute % 60, 15), minute / 15);
        assert_eq!(teum_alarm_valid(minute / 60, minute % 60, 127), 1);
    }
    assert_eq!(teum_day_slot(14, 30, 15), 58);
    assert_eq!(teum_day_slot(24, 0, 15), -1);
    assert_eq!(teum_weekday_index(1, 2), 6);
    for mask in [-1, 0, 128] {
        assert_eq!(teum_alarm_valid(7, 0, mask), 0)
    }
}
#[test]
fn no_future_credit_in_streak() {
    let mut days: Vec<i32> = (1..=31).rev().collect();
    days.extend([1, 1, 8, 33]);
    let stats = streak(days, 12);
    assert_eq!(&stats[..4], &[12, 31, 7, 30]);
    assert_eq!(streak(vec![5, 6, 6], 7)[0], 2);
    assert_eq!(streak(vec![5, 6, 6], 8)[0], 0);
    assert_eq!(streak(vec![], 8)[2], i32::MIN);
}
#[test]
fn graphemes_visibility_and_strict_retention() {
    assert_eq!(count("  \t가족 👨‍👩‍👧‍👦\n"), 4);
    assert_eq!(count("가"), 1);
    assert_eq!(teum_note_visible(0, 0, 1, 0), 1);
    assert_eq!(teum_note_visible(1, 1, 1, 1), 0);
    assert_eq!(teum_should_purge(100., 2592100.), 0);
    assert_eq!(teum_should_purge(100., 2592101.), 1);
}
#[test]
fn groups_and_inclusive_filters() {
    assert_eq!(teum_join(280, 1, 280, -1800., 1800., 1, 0), 1);
    for (gap, same, media) in [(1801., 1, 0), (0., 0, 0), (1., 1, 1)] {
        assert_eq!(teum_join(1, 1, 280, gap, 1800., same, media), 0);
    }
    assert_eq!(teum_matches(5, 5, 5, 10, 10, 10, 7, 64), 1);
    assert_eq!(teum_matches(5, 5, 5, 10, 10, 10, 1, 64), 0);
}

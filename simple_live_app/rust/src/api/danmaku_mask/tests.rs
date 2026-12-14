use super::DanmakuMask;

fn filter(mask: &mut DanmakuMask, texts: &[&str], now_ms: u64) -> Vec<u8> {
    mask.allow_list_batch(texts.iter().map(|text| (*text).to_owned()).collect(), now_ms)
}

#[test]
fn frequency_off_keeps_one_copy_until_its_bucket_expires() {
    let mut mask = DanmakuMask::new(15, false, 1);
    assert_eq!(filter(&mut mask, &["a", "a", "b"], 1000), [1, 0, 1]);
    assert_eq!(filter(&mut mask, &["a", "b"], 15_999), [0, 0]);
    assert_eq!(filter(&mut mask, &["a", "b"], 16_000), [1, 1]);
}

#[test]
fn frequency_limit_counts_repetitions_in_the_same_bucket() {
    let mut mask = DanmakuMask::new(10, false, 3);
    assert_eq!(filter(&mut mask, &["a", "a", "a", "a", "b"], 0), [1, 1, 1, 0, 1]);
    assert_eq!(filter(&mut mask, &["a", "b", "b", "b"], 9999), [0, 1, 1, 0]);
    assert_eq!(filter(&mut mask, &["a", "a", "a", "a", "b"], 10_000), [1, 1, 1, 0, 1]);
}

#[test]
fn expiring_one_bucket_keeps_counts_from_later_buckets() {
    let mut mask = DanmakuMask::new(3, false, 3);
    assert_eq!(filter(&mut mask, &["a", "a"], 100), [1, 1]);
    assert_eq!(filter(&mut mask, &["a", "a"], 1100), [1, 0]);
    assert_eq!(filter(&mut mask, &["a"], 3099), [0]);
    assert_eq!(filter(&mut mask, &["a", "a", "a"], 3100), [1, 1, 0]);
    assert_eq!(filter(&mut mask, &["a", "a"], 4100), [1, 0]);
}

#[test]
fn normalization_retains_the_existing_case_space_and_punctuation_rules() {
    let mut mask = DanmakuMask::new(15, true, 1);
    assert_eq!(
        filter(&mut mask, &["  Hi ！\t", "h i?", "HI。", "hi:", "中文！", "中 文"], 100),
        [1, 0, 0, 1, 1, 0],
    );
    let mut exact = DanmakuMask::new(15, false, 1);
    assert_eq!(filter(&mut exact, &[" A ", "a", "A", "A!", "a"], 100), [1, 1, 1, 1, 0]);
}

#[test]
fn timestamp_zero_is_a_valid_window_start() {
    let mut mask = DanmakuMask::new(2, false, 1);
    assert_eq!(filter(&mut mask, &["a"], 0), [1]);
    assert_eq!(filter(&mut mask, &["a"], 1999), [0]);
    assert_eq!(filter(&mut mask, &["a"], 2000), [1]);
}

#[test]
fn rejected_messages_do_not_extend_the_window_or_allocate_history() {
    let mut mask = DanmakuMask::new(10, false, 1);
    assert_eq!(filter(&mut mask, &["a"], 100), [1]);
    for timestamp in 101..10_100 {
        assert_eq!(filter(&mut mask, &["a"], timestamp), [0]);
    }
    assert_eq!(mask.frequencies.len(), 1);
    assert_eq!(mask.buckets.iter().map(Vec::len).sum::<usize>(), 1);
    assert_eq!(filter(&mut mask, &["a"], 10_100), [1]);
}

#[test]
fn a_long_gap_clears_history_without_iterating_over_elapsed_seconds() {
    let mut mask = DanmakuMask::new(45, false, 2);
    assert_eq!(filter(&mut mask, &["a", "a", "b"], 100), [1, 1, 1]);
    assert_eq!(filter(&mut mask, &["a"], u64::MAX - 1000), [1]);
    assert_eq!(mask.frequencies.len(), 1);
    assert_eq!(mask.buckets.iter().map(Vec::len).sum::<usize>(), 1);
    assert_eq!(filter(&mut mask, &["a", "a"], u64::MAX), [1, 0]);
}

#[test]
fn a_clock_rollback_does_not_expire_or_duplicate_counts() {
    let mut mask = DanmakuMask::new(10, false, 1);
    assert_eq!(filter(&mut mask, &["a"], 1000), [1]);
    assert_eq!(filter(&mut mask, &["a"], 0), [0]);
    assert_eq!(filter(&mut mask, &["a"], 10_999), [0]);
    assert_eq!(filter(&mut mask, &["a"], 11_000), [1]);
}

#[test]
fn batch_boundaries_do_not_change_order_or_frequency_results() {
    let input: Vec<String> = (0..5000).map(|index| format!("text-{}", index % 1700)).collect();
    let mut whole = DanmakuMask::new(15, true, 2);
    let expected = whole.allow_list_batch(input.clone(), 1000);
    let mut bounded = DanmakuMask::new(15, true, 2);
    let actual: Vec<u8> = input.chunks(256)
        .flat_map(|chunk| bounded.allow_list_batch(chunk.to_vec(), 1000))
        .collect();
    assert_eq!(actual, expected);
    assert_eq!(actual.iter().filter(|&&allowed| allowed == 1).count(), 3400);
}

#[test]
fn sustained_unique_traffic_retains_only_the_current_window() {
    let mut mask = DanmakuMask::new(15, false, 1);
    for second in 0..600 {
        let texts = (0..256).map(|index| format!("{second}-{index}")).collect();
        assert_eq!(mask.allow_list_batch(texts, second * 1000), vec![1; 256]);
        assert!(mask.frequencies.len() <= 15 * 256);
        assert!(mask.buckets.iter().map(Vec::len).sum::<usize>() <= 15 * 256);
    }
}

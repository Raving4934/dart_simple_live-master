use regex::Regex;
use std::collections::HashMap;
use xxhash_rust::xxh3::xxh3_64;

/// 按秒分桶；每种归一化文本在窗口内最多显示 max_frequency 次。
#[flutter_rust_bridge::frb(opaque)]
pub struct DanmakuMask {
    max_frequency: u16,
    normalizer: Option<Regex>,
    buckets: Vec<Vec<u64>>,
    frequencies: HashMap<u64, u16>,
    current_bucket: usize,
    last_shift_ms: Option<u64>,
}

#[flutter_rust_bridge::frb(sync)]
impl DanmakuMask {
    pub fn new(window_seconds: u16, use_normalization: bool, max_frequency: u16) -> Self {
        Self {
            max_frequency: max_frequency.max(1),
            normalizer: use_normalization.then(|| Regex::new(r"[\s~!！?？,.，。]+").unwrap()),
            buckets: (0..window_seconds.max(1)).map(|_| Vec::new()).collect(),
            frequencies: HashMap::new(),
            current_bucket: 0,
            last_shift_ms: None,
        }
    }

    /// 1 = 允许，0 = 屏蔽；同步处理使调用方能在批量达到上限时立即排空。
    pub fn allow_list_batch(&mut self, texts: Vec<String>, now_ms: u64) -> Vec<u8> {
        self.shift_if_needed(now_ms);
        texts
            .into_iter()
            .map(|text| {
                let normalized = match &self.normalizer {
                    Some(re) => re.replace_all(&text.to_lowercase(), "").into_owned(),
                    None => text,
                };
                let hash = xxh3_64(normalized.as_bytes());
                let frequency = self.frequencies.entry(hash).or_default();
                if *frequency >= self.max_frequency {
                    return 0;
                }
                *frequency += 1;
                self.buckets[self.current_bucket].push(hash);
                1
            })
            .collect()
    }

    pub fn dispose(self) {}

    fn shift_if_needed(&mut self, now_ms: u64) {
        let Some(last_shift_ms) = self.last_shift_ms else {
            self.last_shift_ms = Some(now_ms);
            return;
        };
        let shifts = now_ms.saturating_sub(last_shift_ms) / 1000;
        if shifts == 0 {
            return;
        }
        self.last_shift_ms = Some(last_shift_ms + shifts * 1000);

        // 长时间没有输入时只清理一轮，耗时不随后台持续时间增长。
        if shifts >= self.buckets.len() as u64 {
            self.buckets.iter_mut().for_each(Vec::clear);
            self.frequencies.clear();
            self.current_bucket = 0;
            return;
        }
        for _ in 0..shifts {
            self.current_bucket = (self.current_bucket + 1) % self.buckets.len();
            for hash in self.buckets[self.current_bucket].drain(..) {
                let frequency = self.frequencies.get_mut(&hash).unwrap();
                *frequency -= 1;
                if *frequency == 0 {
                    self.frequencies.remove(&hash);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests;

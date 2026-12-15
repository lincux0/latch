pub const BRACKETED_PASTE_START: &[u8] = b"\x1b[200~";
pub const BRACKETED_PASTE_END: &[u8] = b"\x1b[201~";

pub fn encode_bracketed_paste(data: &[u8]) -> Vec<u8> {
    let mut encoded = Vec::with_capacity(
        BRACKETED_PASTE_START.len() + data.len() + BRACKETED_PASTE_END.len() + 1,
    );
    encoded.extend_from_slice(BRACKETED_PASTE_START);
    encoded.extend_from_slice(data);
    encoded.extend_from_slice(BRACKETED_PASTE_END);
    encoded.push(b'\r');
    encoded
}

pub fn clamp_virtual_width(cols: u16) -> u16 {
    cols.clamp(80, 100)
}

pub fn clamp_rows(rows: u16) -> u16 {
    rows.max(10)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bracketed_paste_wraps_multiline_and_appends_enter() {
        let encoded = encode_bracketed_paste("第一行\nsecond line\n".as_bytes());
        assert!(encoded.starts_with(BRACKETED_PASTE_START));
        assert!(encoded.ends_with(b"\x1b[201~\r"));
        assert_eq!(
            &encoded[BRACKETED_PASTE_START.len()..encoded.len() - BRACKETED_PASTE_END.len() - 1],
            "第一行\nsecond line\n".as_bytes()
        );
    }

    #[test]
    fn bracketed_paste_does_not_split_chinese_utf8() {
        let encoded = encode_bracketed_paste("你好，世界".as_bytes());
        let inner_start = BRACKETED_PASTE_START.len();
        let inner_end = encoded.len() - BRACKETED_PASTE_END.len() - 1;
        assert_eq!(
            std::str::from_utf8(&encoded[inner_start..inner_end]).unwrap(),
            "你好，世界"
        );
    }

    #[test]
    fn virtual_width_is_clamped_to_80_100_and_rows_to_minimum() {
        assert_eq!(clamp_virtual_width(70), 80);
        assert_eq!(clamp_virtual_width(90), 90);
        assert_eq!(clamp_virtual_width(120), 100);
        assert_eq!(clamp_rows(0), 10);
    }
}

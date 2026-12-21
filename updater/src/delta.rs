use anyhow::{Context, Result, ensure};
use sha2::{Digest, Sha256};

fn take<'a>(input: &mut &'a [u8], size: usize) -> Result<&'a [u8]> {
    let (bytes, rest) = input.split_at_checked(size).context("incomplete patch")?;
    *input = rest;
    Ok(bytes)
}

fn number(input: &mut &[u8]) -> Result<usize> {
    Ok(u32::from_le_bytes(take(input, 4)?.try_into()?) as usize)
}

pub fn apply(stock: &[u8], mut data: &[u8]) -> Result<Vec<u8>> {
    ensure!(
        data.len() < stock.len() / 4 && take(&mut data, 4)? == b"IFD1",
        "unsupported patch"
    );
    ensure!(number(&mut data)? == stock.len(), "wrong original DLL size");
    let size = number(&mut data)?;
    ensure!((1..=32 << 20).contains(&size), "invalid output size");
    ensure!(
        take(&mut data, 32)? == &Sha256::digest(stock)[..],
        "unsupported original DLL"
    );
    let digest = take(&mut data, 32)?;
    let mut output = stock.to_vec();
    output.resize(size, 0);
    let mut end = 0;
    while !data.is_empty() {
        let offset = number(&mut data)?;
        let length = number(&mut data)?;
        ensure!(
            offset >= end && length != 0 && offset <= size && length <= size - offset,
            "invalid patch range"
        );
        end = offset + length;
        output[offset..end].copy_from_slice(take(&mut data, length)?);
    }
    ensure!(
        digest == &Sha256::digest(&output)[..],
        "patched DLL checksum mismatch"
    );
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checked_runs() {
        let original = vec![42; 2048];
        let mut target = original.clone();
        target.resize(2051, 0);
        target[2049] = 99;
        let mut patch = b"IFD1".to_vec();
        patch.extend(2048u32.to_le_bytes());
        patch.extend(2051u32.to_le_bytes());
        patch.extend(Sha256::digest(&original));
        patch.extend(Sha256::digest(&target));
        patch.extend(2049u32.to_le_bytes());
        patch.extend(1u32.to_le_bytes());
        patch.push(99);
        assert_eq!(apply(&original, &patch).unwrap(), target);
        for len in 0..patch.len() {
            assert!(apply(&original, &patch[..len]).is_err());
        }
        for i in 0..patch.len() {
            let mut broken = patch.clone();
            broken[i] ^= 1;
            assert!(apply(&original, &broken).is_err());
        }
        patch.extend_from_within(76..);
        assert!(apply(&original, &patch).is_err());
    }
}

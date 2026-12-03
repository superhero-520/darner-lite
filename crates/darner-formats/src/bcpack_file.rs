//! A caller-selected copy of the common BCPack format tables.
use std::fs::{self, File};
use std::io::{self, Read};
use std::path::Path;

use super::TABLES_SIZE;

const EXPECTED_BLAKE3: &str = "f0f032aa310e7cfd431c075d2816decdd39d21b1927cbffc38386599c0de73c0";

pub(super) fn read_checked(path: &Path) -> io::Result<Vec<u8>> {
    // Reject a directory or special file before opening it for a blocking read.
    let metadata = fs::metadata(path)?;
    if !metadata.is_file() || metadata.len() != TABLES_SIZE as u64 {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "expected a regular 77,982-byte BCPack table file",
        ));
    }
    read_table(File::open(path)?, EXPECTED_BLAKE3)
}

fn read_table(reader: impl Read, expected_hash: &str) -> io::Result<Vec<u8>> {
    // The file can change after metadata(). Read at most one byte past the end.
    let mut data = Vec::with_capacity(TABLES_SIZE + 1);
    reader.take(TABLES_SIZE as u64 + 1).read_to_end(&mut data)?;
    if data.len() != TABLES_SIZE {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "incorrect BCPack table length",
        ));
    }
    if blake3::hash(&data).to_hex().as_str() != expected_hash {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            "BCPack table BLAKE3 mismatch",
        ));
    }
    Ok(data)
}

#[cfg(test)]
mod tests {
    use super::*;
    use io::{Cursor, ErrorKind};

    #[test]
    fn authenticates_every_byte_and_bounds_the_read() {
        let mut data = vec![42; TABLES_SIZE];
        let digest = blake3::hash(&data).to_hex();
        assert_eq!(read_table(&data[..], &digest).unwrap(), data);
        data[TABLES_SIZE - 1] ^= 1;
        assert_eq!(
            read_table(&data[..], &digest).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        assert_eq!(
            read_table(&data[1..], &digest).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        let mut oversized = Cursor::new(vec![0; 2 * TABLES_SIZE]);
        assert_eq!(
            read_table(&mut oversized, &digest).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        assert_eq!(oversized.position(), TABLES_SIZE as u64 + 1);
    }

    #[test]
    fn loading_a_caller_selected_file_never_accepts_substitute_data() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("table");
        assert_eq!(read_checked(&path).unwrap_err().kind(), ErrorKind::NotFound);
        assert_eq!(
            read_checked(dir.path()).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        fs::write(&path, b"short").unwrap();
        assert_eq!(
            read_checked(&path).unwrap_err().kind(),
            ErrorKind::InvalidData
        );
        fs::write(&path, vec![0; TABLES_SIZE]).unwrap();
        let error = read_checked(&path).unwrap_err();
        assert_eq!(error.kind(), ErrorKind::InvalidData);
        assert!(error.to_string().contains("BLAKE3"));
    }
}

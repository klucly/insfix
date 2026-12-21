"""PE helper checks without any game inputs."""
import struct
import unittest

if __package__:
    from .pe import align, parse_pe, pe_checksum, rva_to_off
else:
    from pe import align, parse_pe, pe_checksum, rva_to_off


class PeTest(unittest.TestCase):
    def setUp(self):
        data = self.data = bytearray(0x400)
        data[:2] = b"MZ"
        struct.pack_into("<I", data, 0x3c, 64)
        struct.pack_into("<4sHHIIIHH", data, 64, b"PE\0\0", 0x14c, 1, 0, 0, 0, 224, 0)
        struct.pack_into("<H", data, 88, 0x10b)
        struct.pack_into("<I", data, 88 + 92, 16)
        struct.pack_into("<8sIIII", data, 88 + 224, b".data", 0x300, 0x1000, 0x200, 0x200)

    def test_section(self):
        pe = parse_pe(self.data)
        self.assertEqual(rva_to_off(pe, 0x11ff), 0x3ff)
        with self.assertRaises(SystemExit):
            rva_to_off(pe, 0x1200)  # Zero-filled virtual tail.

    def test_truncated(self):
        for n in (0, 63, 69, 311, 351, 1023):
            with self.subTest(size=n), self.assertRaises(SystemExit):
                parse_pe(self.data[:n])

    def test_checksum(self):
        self.assertEqual(pe_checksum(b"\x01\0abcd\x02", 2), 10)
        self.assertEqual(pe_checksum(b"\xff\xffabcd\x01", 2), 8)
        self.assertEqual(align(513, 512), 1024)

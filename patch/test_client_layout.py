"""Offline checks for the 32-bit client layout and position independence."""
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

if __package__:
    from . import build
else:
    import build


class ClientLayoutTest(unittest.TestCase):
    def test_linux_interrupt_rejected_only_as_an_instruction(self):
        with tempfile.TemporaryDirectory() as tmp:
            obj = Path(tmp) / "test.o"
            for code in (b"mov $0x80cd, %eax", b"int $0x80"):
                subprocess.run(["as", "--32", "-o", obj], input=b".text\n" + code + b"\n", check=True)
                if code.startswith(b"mov"):
                    build.check_client_instructions(obj)
                else:
                    with self.assertRaisesRegex(SystemExit, "Linux syscall"):
                        build.check_client_instructions(obj)

    def test_scheduler_offsets_follow_native_labels(self):
        sym = dict(vars=4096, queue=4096 + 196, cb_depth=4103, rust_offset_cb_depth=7)
        build.check_scheduler_layout(sym)
        sym["cb_depth"] += 1
        with self.assertRaisesRegex(SystemExit, "cb_depth"):
            build.check_scheduler_layout(sym)

    def test_absolute_pointer_is_rejected_before_linking(self):
        with tempfile.TemporaryDirectory() as tmp:
            obj = Path(tmp) / "pointer.o"
            subprocess.run(["as", "--32", "-o", obj], input=b".data\n.long target\n.text\ntarget: ret\n",
                           check=True)
            with self.assertRaisesRegex(SystemExit, "R_386_32"):
                build.check_relocations([obj])

    def link(self, size):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        obj = Path(tmp.name) / "sample.o"
        elf = obj.with_suffix(".elf")
        source = f"""
            .text
            .long message - .
            .long state - .
            .space {size - 8}, 0x90
            .section .rodata
            message: .byte 2
            .data
            state: .byte 1
        """
        subprocess.run(["as", "--32", "-o", obj], input=source.encode(), check=True)
        build.check_relocations([obj])
        subprocess.run(["ld", "-m", "elf_i386", "-T", build.PATCH / "cave32.ld",
                        "-o", elf, obj], check=True)
        return build.read_sections(elf)

    def headers(self):
        return dict(nsec=5, sec=512, size_headers=1024, file_align=512, sect_align=4096,
                    image=build.IMAGE_BASE, size_image=build.CODE_VA - build.IMAGE_BASE,
                    opt=128, coff=108)

    def test_link_and_append_past_old_limit(self):
        for size in (65535, 65536, 65537):
            with self.subTest(size=size):
                sections = self.link(size)
                body = bytearray(1024)
                pe = self.headers()
                headers, image_size = build.append_sections(body, pe, sections)
                self.assertEqual(headers[0]["vsize"], size)
                self.assertEqual(headers[1]["va"], pe["size_image"] + build.align(size, 4096))
                self.assertEqual(headers[1]["rawptr"], 1024 + build.align(size, 512))
                self.assertEqual(headers[2]["va"], headers[1]["va"] + 4096)
                self.assertEqual([h["chars"] >> 29 for h in headers], [3, 2, 6])
                self.assertEqual(image_size, headers[-1]["va"] + 4096)
                for header, (name, _, flags) in zip(headers, build.CLIENT_SECTIONS):
                    start = header["rawptr"]
                    self.assertEqual(body[start:start + header["vsize"]], sections[name][1])
                    self.assertFalse(flags & 0x20000000 and flags & 0x80000000)

    def test_cross_section_references_after_rebase(self):
        pe = self.headers()
        for size in (4096, 65537):
            with self.subTest(size=size):
                body = bytearray(1024)
                headers, _ = build.append_sections(body, pe, self.link(size))
                text, const, data = headers
                for base in (pe["image"], pe["image"] + 0x657D0000):
                    for offset, target in ((0, const), (4, data)):
                        delta, = struct.unpack_from("<i", body, text["rawptr"] + offset)
                        self.assertEqual(base + text["va"] + offset + delta, base + target["va"])

    def test_reject_overlap_or_missing_header_space(self):
        sections = self.link(100)
        pe = self.headers()
        with self.assertRaisesRegex(SystemExit, "no room"):
            build.append_sections(bytearray(1024), dict(pe, size_headers=712), sections)
        sections[".data"] = (build.CODE_VA, b"overlap")
        with self.assertRaisesRegex(SystemExit, "unexpected address"):
            build.append_sections(bytearray(1024), pe, sections)

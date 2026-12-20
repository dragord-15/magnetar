#include "elf_writer.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <sys/stat.h>

typedef struct {
    uint8_t* buf;
    size_t size;
    size_t cap;
} Buf;

static void Buf_init(Buf* b, size_t cap) {
    b->buf = (uint8_t*)malloc(cap);
    b->size = 0;
    b->cap = cap;
}

static void Buf_ensure(Buf* b, size_t extra) {
    if (b->size + extra > b->cap) {
        while (b->cap < b->size + extra) b->cap *= 2;
        b->buf = (uint8_t*)realloc(b->buf, b->cap);
    }
}

static void Buf_write8(Buf* b, uint8_t v) {
    Buf_ensure(b, 1);
    b->buf[b->size++] = v;
}

static void Buf_write16(Buf* b, uint16_t v) {
    Buf_write8(b, v & 0xFF);
    Buf_write8(b, (v >> 8) & 0xFF);
}

static void Buf_write32(Buf* b, uint32_t v) {
    for (int i = 0; i < 4; i++) Buf_write8(b, (v >> (i * 8)) & 0xFF);
}

static void Buf_write64(Buf* b, uint64_t v) {
    for (int i = 0; i < 8; i++) Buf_write8(b, (v >> (i * 8)) & 0xFF);
}

static void Buf_write_bytes(Buf* b, const uint8_t* data, size_t len) {
    Buf_ensure(b, len);
    memcpy(b->buf + b->size, data, len);
    b->size += len;
}

static void Buf_patch32(Buf* b, size_t off, uint32_t v) {
    if (off + 4 > b->size) return;
    for (int i = 0; i < 4; i++) b->buf[off + i] = (uint8_t)((v >> (i * 8)) & 0xFF);
}

static size_t align_up(size_t v, size_t align) {
    return (v + align - 1) & ~(align - 1);
}

static void Buf_align(Buf* b, size_t align) {
    size_t want = align_up(b->size, align);
    while (b->size < want) Buf_write8(b, 0);
}

static uint32_t dynstr_add(Buf* s, const char* str) {
    uint32_t off = (uint32_t)s->size;
    if (str && *str) Buf_write_bytes(s, (const uint8_t*)str, strlen(str));
    Buf_write8(s, 0);
    return off;
}

static int str_in_list(char** list, int count, const char* str) {
    if (!str || !*str) return 1;
    for (int i = 0; i < count; i++) {
        if (list[i] && strcmp(list[i], str) == 0) return 1;
    }
    return 0;
}

static void write_phdr(Buf* b, uint32_t type, uint32_t flags, uint64_t offset,
                       uint64_t vaddr, uint64_t filesz, uint64_t memsz, uint64_t align) {
    Buf_write32(b, type);
    Buf_write32(b, flags);
    Buf_write64(b, offset);
    Buf_write64(b, vaddr);
    Buf_write64(b, vaddr);
    Buf_write64(b, filesz);
    Buf_write64(b, memsz);
    Buf_write64(b, align);
}

static void write_shdr(Buf* b, uint32_t name, uint32_t type, uint64_t flags,
                       uint64_t addr, uint64_t offset, uint64_t size,
                       uint32_t link, uint32_t info, uint64_t align, uint64_t entsize) {
    Buf_write32(b, name);
    Buf_write32(b, type);
    Buf_write64(b, flags);
    Buf_write64(b, addr);
    Buf_write64(b, offset);
    Buf_write64(b, size);
    Buf_write32(b, link);
    Buf_write32(b, info);
    Buf_write64(b, align);
    Buf_write64(b, entsize);
}

static uint8_t* elf_build_static(ELFBuilder* bld, size_t* out_size) {
    Buf elf;
    Buf_init(&elf, 4096);

    size_t total_code = bld->text_size + bld->rodata_size + bld->data_size;
    uint64_t base = MAG_ELF_BASE;
    uint64_t entry = MAG_STATIC_CODE_VADDR;

    Buf_write_bytes(&elf, (uint8_t[]){0x7F,'E','L','F', 2,1,1,0, 0,0,0,0,0,0,0,0}, 16);
    Buf_write16(&elf, 2);
    Buf_write16(&elf, 0x3E);
    Buf_write32(&elf, 1);
    Buf_write64(&elf, entry);
    Buf_write64(&elf, 64);
    Buf_write64(&elf, 0);
    Buf_write32(&elf, 0);
    Buf_write16(&elf, 64);
    Buf_write16(&elf, 56);
    Buf_write16(&elf, 1);
    Buf_write16(&elf, 0);
    Buf_write16(&elf, 0);
    Buf_write16(&elf, 0);

    write_phdr(&elf, 1, 7, 64 + 56, entry, total_code, total_code, 0x10);

    if (bld->text_section) Buf_write_bytes(&elf, bld->text_section, bld->text_size);
    if (bld->rodata_section) Buf_write_bytes(&elf, bld->rodata_section, bld->rodata_size);
    if (bld->data_section) Buf_write_bytes(&elf, bld->data_section, bld->data_size);

    *out_size = elf.size;
    return elf.buf;
}

static uint32_t gnu_hash_string(const char* str) {
    uint64_t h = 5381;
    for (const unsigned char* p = (const unsigned char*)str; *p; p++)
        h = h * 33 + *p;
    return (uint32_t)h;
}

static uint32_t elf_hash_string(const char* str) {
    uint32_t h = 0;
    for (const unsigned char* p = (const unsigned char*)str; *p; p++) {
        h = (h << 4) + *p;
        uint32_t g = h & 0xF0000000u;
        if (g) h ^= g >> 24;
        h &= ~g;
    }
    return h;
}

static const char* symbol_library(ELFBuilder* bld, const char* symbol) {
    for (size_t i = 0; i < bld->import_count; i++) {
        if (strcmp(bld->imports[i].symbol, symbol) == 0)
            return bld->imports[i].library;
    }
    return NULL;
}

static uint8_t* elf_build_dynamic(ELFBuilder* bld, size_t* out_size) {
    static const char* interp = "/lib64/ld-linux-x86-64.so.2";
    static const char* ver_name = "GLIBC_2.2.5";
    size_t interp_size = strlen(interp) + 1;
    uint64_t base = MAG_ELF_BASE;
    uint64_t code_off = MAG_DYNAMIC_HEADERS;
    uint64_t code_vaddr = base + code_off;
    const size_t phnum = 6;

    char** libs = NULL;
    int lib_count = 0;
    for (size_t i = 0; i < bld->needed_count; i++) {
        const char* name = bld->needed[i];
        if (!str_in_list(libs, lib_count, name)) {
            libs = (char**)realloc(libs, sizeof(char*) * (size_t)(lib_count + 1));
            libs[lib_count++] = name;
        }
    }
    for (size_t i = 0; i < bld->import_count; i++) {
        const char* name = bld->imports[i].library;
        if (!str_in_list(libs, lib_count, name)) {
            libs = (char**)realloc(libs, sizeof(char*) * (size_t)(lib_count + 1));
            libs[lib_count++] = name;
        }
    }

    char** syms = NULL;
    int sym_count = 0;
    for (size_t i = 0; i < bld->import_count; i++) {
        const char* name = bld->imports[i].symbol;
        if (!str_in_list(syms, sym_count, name)) {
            syms = (char**)realloc(syms, sizeof(char*) * (size_t)(sym_count + 1));
            syms[sym_count++] = name;
        }
    }

    Buf dynstr;
    Buf_init(&dynstr, 128);
    Buf_write8(&dynstr, 0);
    uint32_t* lib_names = (uint32_t*)calloc((size_t)(lib_count + 1), sizeof(uint32_t));
    uint32_t* sym_names = (uint32_t*)calloc((size_t)(sym_count + 1), sizeof(uint32_t));
    uint32_t* versym = (uint32_t*)calloc((size_t)(sym_count + 1), sizeof(uint32_t));
    for (int i = 0; i < lib_count; i++) lib_names[i] = dynstr_add(&dynstr, libs[i]);
    for (int i = 0; i < sym_count; i++) sym_names[i] = dynstr_add(&dynstr, syms[i]);
    uint32_t ver_name_off = dynstr_add(&dynstr, ver_name);
    uint32_t libc_name_off = 0;
    for (int i = 0; i < lib_count; i++) {
        if (strcmp(libs[i], "libc.so.6") == 0) { libc_name_off = lib_names[i]; break; }
    }
    for (int i = 0; i < sym_count; i++) {
        const char* lib = symbol_library(bld, syms[i]);
        versym[i + 1] = (lib && strcmp(lib, "libc.so.6") == 0) ? 2u : 1u;
    }

    Buf shstr;
    Buf_init(&shstr, 128);
    uint32_t sh_null = (uint32_t)shstr.size; Buf_write8(&shstr, 0);
    uint32_t sh_interp = (uint32_t)shstr.size; dynstr_add(&shstr, ".interp");
    uint32_t sh_text = (uint32_t)shstr.size; dynstr_add(&shstr, ".text");
    uint32_t sh_dynstr = (uint32_t)shstr.size; dynstr_add(&shstr, ".dynstr");
    uint32_t sh_dynsym = (uint32_t)shstr.size; dynstr_add(&shstr, ".dynsym");
    uint32_t sh_hash = (uint32_t)shstr.size; dynstr_add(&shstr, ".hash");
    uint32_t sh_gnu_hash = (uint32_t)shstr.size; dynstr_add(&shstr, ".gnu.hash");
    uint32_t sh_verneed = (uint32_t)shstr.size; dynstr_add(&shstr, ".gnu.version_r");
    uint32_t sh_versym = (uint32_t)shstr.size; dynstr_add(&shstr, ".gnu.version");
    uint32_t sh_rela = (uint32_t)shstr.size; dynstr_add(&shstr, ".rela.dyn");
    uint32_t sh_got = (uint32_t)shstr.size; dynstr_add(&shstr, ".got");
    uint32_t sh_dynamic = (uint32_t)shstr.size; dynstr_add(&shstr, ".dynamic");
    uint32_t sh_shstr = (uint32_t)shstr.size; dynstr_add(&shstr, ".shstrtab");

    size_t code_len = bld->pool_start <= bld->text_size ? bld->pool_start : bld->text_size;
    size_t pool_len = bld->text_size - code_len;
    size_t code_end_off = code_off + code_len;
    size_t pool_off = MAG_DYNAMIC_POOL_OFF;
    size_t pool_data_len = pool_len + bld->rodata_size + bld->data_size;
    size_t tables_off = MAG_DYNAMIC_TABLES_OFF;
    size_t interp_off = tables_off;
    size_t cursor = interp_off + interp_size;
    cursor = align_up(cursor, 8);
    size_t dynstr_off = cursor;
    size_t dynstr_size = dynstr.size;
    cursor += dynstr_size;
    cursor = align_up(cursor, 8);
    size_t dynsym_off = cursor;
    size_t dynsym_size = (size_t)(sym_count + 1) * 24;
    cursor += dynsym_size;
    cursor = align_up(cursor, 4);
    size_t hash_off = cursor;
    size_t hash_size = 16 + (size_t)sym_count * 4;
    cursor += hash_size;
    cursor = align_up(cursor, 8);
    size_t gnu_hash_off = cursor;
    size_t gnu_hash_size = 28 + (sym_count > 0 ? (size_t)(sym_count - 1) * 4 : 0);
    cursor += gnu_hash_size;
    cursor = align_up(cursor, 4);
    size_t verneed_off = cursor;
    size_t verneed_size = 32;
    cursor += verneed_size;
    cursor = align_up(cursor, 2);
    size_t versym_off = cursor;
    size_t versym_size = (size_t)(sym_count + 1) * 2;
    cursor += versym_size;
    cursor = align_up(cursor, 8);
    size_t rela_off = cursor;
    size_t rela_size = (size_t)sym_count * 24;
    cursor += rela_size;
    size_t tables_end = cursor;
    cursor = align_up(cursor, MAG_DYNAMIC_DYNDATA_OFF);
    size_t got_off = cursor;
    size_t got_size = (size_t)sym_count * 8;
    cursor += got_size;
    cursor = align_up(cursor, 8);
    size_t dyn_count = (size_t)(13 + lib_count);
    size_t dynamic_off = cursor;
    size_t dynamic_size = dyn_count * 16;
    cursor += dynamic_size;
    size_t dynamic_end = cursor;
    cursor = align_up(cursor, 8);
    size_t shstr_off = cursor;
    size_t shstr_size = shstr.size;
    cursor += shstr_size;
    cursor = align_up(cursor, 8);
    size_t shoff = cursor;
    size_t section_count = 13;
    size_t file_size = shoff + section_count * 64;

    Buf elf;
    Buf_init(&elf, file_size > 4096 ? file_size : 4096);

    Buf_write_bytes(&elf, (uint8_t[]){0x7F,'E','L','F', 2,1,1,0, 0,0,0,0,0,0,0,0}, 16);
    Buf_write16(&elf, 2);
    Buf_write16(&elf, 0x3E);
    Buf_write32(&elf, 1);
    Buf_write64(&elf, code_vaddr);
    Buf_write64(&elf, 64);
    Buf_write64(&elf, shoff);
    Buf_write32(&elf, 0);
    Buf_write16(&elf, 64);
    Buf_write16(&elf, 56);
    Buf_write16(&elf, (uint16_t)phnum);
    Buf_write16(&elf, 64);
    Buf_write16(&elf, (uint16_t)section_count);
    Buf_write16(&elf, 12);

    write_phdr(&elf, 3, 4, interp_off, base + interp_off, interp_size, interp_size, 1);
    write_phdr(&elf, 1, 5, 0, base, code_end_off, code_end_off, 0x1000);
    write_phdr(&elf, 1, 6, pool_off, base + pool_off, pool_data_len, pool_data_len, 0x1000);
    write_phdr(&elf, 1, 4, tables_off, base + tables_off,
               tables_end - tables_off, tables_end - tables_off, 0x1000);
    write_phdr(&elf, 1, 6, got_off, base + got_off,
               dynamic_end - got_off, dynamic_end - got_off, 0x1000);
    write_phdr(&elf, 2, 6, dynamic_off, base + dynamic_off, dynamic_size, dynamic_size, 8);

    if (bld->text_section && code_len) Buf_write_bytes(&elf, bld->text_section, code_len);
    Buf_align(&elf, MAG_DYNAMIC_POOL_OFF);
    if (bld->text_section && pool_len)
        Buf_write_bytes(&elf, bld->text_section + code_len, pool_len);
    if (bld->rodata_section) Buf_write_bytes(&elf, bld->rodata_section, bld->rodata_size);
    if (bld->data_section) Buf_write_bytes(&elf, bld->data_section, bld->data_size);
    Buf_align(&elf, MAG_DYNAMIC_TABLES_OFF);

    for (size_t i = 0; i < bld->import_count; i++) {
        int sym_index = -1;
        for (int j = 0; j < sym_count; j++) {
            if (strcmp(syms[j], bld->imports[i].symbol) == 0) { sym_index = j; break; }
        }
        if (sym_index < 0) continue;
        uint64_t got_slot = base + got_off + (uint64_t)sym_index * 8;
        int32_t disp = (int32_t)(got_slot - (code_vaddr + bld->imports[i].patch_offset + 4));
        Buf_patch32(&elf, (size_t)(code_off + bld->imports[i].patch_offset), (uint32_t)disp);
    }

    Buf_write_bytes(&elf, (const uint8_t*)interp, interp_size);
    Buf_align(&elf, 8);
    Buf_write_bytes(&elf, dynstr.buf, dynstr.size);
    Buf_align(&elf, 8);

    for (int i = 0; i <= sym_count; i++) {
        uint32_t name = i == 0 ? 0 : sym_names[i - 1];
        uint8_t info = i == 0 ? 0 : 0x12;
        Buf_write32(&elf, name);
        Buf_write8(&elf, info);
        Buf_write8(&elf, 0);
        Buf_write16(&elf, 0);
        Buf_write64(&elf, 0);
        Buf_write64(&elf, 0);
    }

    Buf_align(&elf, 4);
    Buf_write32(&elf, 1);
    Buf_write32(&elf, (uint32_t)(sym_count + 1));
    Buf_write32(&elf, sym_count > 0 ? 1 : 0);
    for (int i = 0; i <= sym_count; i++) {
        uint32_t next = (i > 0 && i < sym_count) ? (uint32_t)(i + 1) : 0;
        Buf_write32(&elf, next);
    }

    Buf_align(&elf, 8);
    uint64_t bloom = 0;
    for (int i = 0; i < sym_count; i++) {
        uint32_t h = gnu_hash_string(syms[i]);
        bloom |= (1ULL << (h % 64)) | (1ULL << ((h >> 6) % 64));
    }
    Buf_write32(&elf, 1);
    Buf_write32(&elf, sym_count > 0 ? 1u : 0u);
    Buf_write32(&elf, 1);
    Buf_write32(&elf, 6);
    Buf_write64(&elf, bloom);
    Buf_write32(&elf, sym_count > 0 ? 1u : 0u);
    for (int i = 0; i < sym_count - 1; i++) {
        uint32_t h = gnu_hash_string(syms[i]);
        Buf_write32(&elf, i < sym_count - 2 ? (h | 1u) : (h & ~1u));
    }

    Buf_align(&elf, 4);
    Buf_write16(&elf, 1);
    Buf_write16(&elf, 1);
    Buf_write32(&elf, libc_name_off);
    Buf_write32(&elf, 16);
    Buf_write32(&elf, 0);
    Buf_write32(&elf, elf_hash_string(ver_name));
    Buf_write16(&elf, 0);
    Buf_write16(&elf, 2);
    Buf_write32(&elf, ver_name_off);
    Buf_write32(&elf, 0);

    Buf_align(&elf, 2);
    Buf_write16(&elf, 0);
    for (int i = 0; i < sym_count; i++) Buf_write16(&elf, (uint16_t)versym[i + 1]);

    Buf_align(&elf, 8);
    for (int i = 0; i < sym_count; i++) {
        Buf_write64(&elf, base + got_off + (uint64_t)i * 8);
        Buf_write64(&elf, ((uint64_t)(i + 1) << 32) | 6);
        Buf_write64(&elf, 0);
    }

    Buf_align(&elf, MAG_DYNAMIC_DYNDATA_OFF);
    for (int i = 0; i < got_size; i += 8) Buf_write64(&elf, 0);

    Buf_align(&elf, 8);
    for (int i = 0; i < lib_count; i++) {
        Buf_write64(&elf, 1);
        Buf_write64(&elf, lib_names[i]);
    }
    Buf_write64(&elf, 4);
    Buf_write64(&elf, base + hash_off);
    Buf_write64(&elf, 5);
    Buf_write64(&elf, base + dynstr_off);
    Buf_write64(&elf, 6);
    Buf_write64(&elf, base + dynsym_off);
    Buf_write64(&elf, 7);
    Buf_write64(&elf, base + rela_off);
    Buf_write64(&elf, 8);
    Buf_write64(&elf, rela_size);
    Buf_write64(&elf, 9);
    Buf_write64(&elf, 24);
    Buf_write64(&elf, 10);
    Buf_write64(&elf, dynstr_size);
    Buf_write64(&elf, 11);
    Buf_write64(&elf, 24);
    Buf_write64(&elf, 0x6FFFFEF5ULL);
    Buf_write64(&elf, base + gnu_hash_off);
    Buf_write64(&elf, 0x6FFFFFF0ULL);
    Buf_write64(&elf, base + versym_off);
    Buf_write64(&elf, 0x6FFFFFFEULL);
    Buf_write64(&elf, base + verneed_off);
    Buf_write64(&elf, 0x6FFFFFFFULL);
    Buf_write64(&elf, 1);
    Buf_write64(&elf, 0);
    Buf_write64(&elf, 0);

    Buf_align(&elf, 8);
    Buf_write_bytes(&elf, shstr.buf, shstr.size);
    Buf_align(&elf, 8);

    write_shdr(&elf, sh_null, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    write_shdr(&elf, sh_interp, 1, 2, base + interp_off, interp_off, interp_size, 0, 0, 1, 0);
    write_shdr(&elf, sh_text, 1, 6, code_vaddr, code_off, code_len, 0, 0, 16, 0);
    write_shdr(&elf, sh_dynstr, 3, 2, base + dynstr_off, dynstr_off, dynstr_size, 0, 0, 1, 0);
    write_shdr(&elf, sh_dynsym, 11, 2, base + dynsym_off, dynsym_off, dynsym_size, 3, 1, 8, 24);
    write_shdr(&elf, sh_hash, 5, 2, base + hash_off, hash_off, hash_size, 4, 0, 4, 4);
    write_shdr(&elf, sh_gnu_hash, 0x6FFFFFF6u, 2, base + gnu_hash_off, gnu_hash_off, gnu_hash_size, 4, 0, 8, 0);
    write_shdr(&elf, sh_verneed, 0x6FFFFFFEu, 2, base + verneed_off, verneed_off, verneed_size, 3, 1, 4, 0);
    write_shdr(&elf, sh_versym, 0x6FFFFFFFu, 2, base + versym_off, versym_off, versym_size, 4, 0, 2, 2);
    write_shdr(&elf, sh_rela, 4, 2, base + rela_off, rela_off, rela_size, 4, 0, 8, 24);
    write_shdr(&elf, sh_got, 1, 3, base + got_off, got_off, got_size, 0, 0, 8, 8);
    write_shdr(&elf, sh_dynamic, 6, 3, base + dynamic_off, dynamic_off, dynamic_size, 3, 0, 8, 16);
    write_shdr(&elf, sh_shstr, 3, 0, 0, shstr_off, shstr_size, 0, 0, 1, 0);

    free(libs);
    free(syms);
    free(lib_names);
    free(sym_names);
    free(versym);
    free(dynstr.buf);
    free(shstr.buf);

    *out_size = elf.size;
    return elf.buf;
}

uint8_t* elf_build(ELFBuilder* bld, size_t* out_size) {
    if (bld->dynamic)
        return elf_build_dynamic(bld, out_size);
    return elf_build_static(bld, out_size);
}

int elf_write_file(const char* path, uint8_t* data, size_t size) {
    FILE* f = fopen(path, "wb");
    if (!f) return -1;
    fwrite(data, 1, size, f);
    fclose(f);
    chmod(path, 0755);
    return 0;
}

void elf_free(uint8_t* data) {
    free(data);
}

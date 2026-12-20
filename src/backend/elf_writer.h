#ifndef MAGNETAR_ELF_WRITER_H
#define MAGNETAR_ELF_WRITER_H

#include "backend.h"
#include <stdint.h>
#include <stddef.h>

#define MAG_ELF_BASE         0x400000ULL
#define MAG_STATIC_HEADERS   120ULL
#define MAG_DYNAMIC_HEADERS  400ULL
#define MAG_STATIC_CODE_VADDR  (MAG_ELF_BASE + MAG_STATIC_HEADERS)
#define MAG_DYNAMIC_CODE_VADDR (MAG_ELF_BASE + MAG_DYNAMIC_HEADERS)
#define MAG_DYNAMIC_POOL_OFF   0x1000ULL
#define MAG_DYNAMIC_TABLES_OFF 0x2000ULL
#define MAG_DYNAMIC_DYNDATA_OFF 0x3000ULL
#define MAG_DYNAMIC_POOL_VADDR (MAG_ELF_BASE + MAG_DYNAMIC_POOL_OFF)

typedef struct {
    uint8_t* text_section;
    size_t text_size;
    uint8_t* data_section;
    size_t data_size;
    uint8_t* rodata_section;
    size_t rodata_size;
    uint64_t entry_point;
    int dynamic;
    uint32_t pool_start;
    char** needed;
    size_t needed_count;
    DynamicImport* imports;
    size_t import_count;
} ELFBuilder;

uint8_t* elf_build(ELFBuilder* builder, size_t* out_size);
int elf_write_file(const char* path, uint8_t* data, size_t size);
void elf_free(uint8_t* data);

#endif
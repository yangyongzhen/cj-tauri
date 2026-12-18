/*
 * fix_pe_pdata.c — PE 后处理（issue #17 的 GCC-LTO 静态库单文件附带步骤）
 *
 * 为什么需要：`gcc -O2 -r -nostdlib --whole-archive lib.a` 把 GCC-LTO 归档重编为纯机器码
 * relocatable `.o` 绕开 ld.lld 读不了 GIMPLE IR 的假象链接；但合并多个目标的 `.pdata`
 * 后可能出现全零占位/乱序，且 ld.lld 链接混合 gcc 对象 + windres 资源对象时，PE 的
 * DataDirectory（Exception / Resource）需要复核——否则 Windows x64 异常展开会报
 * "UnwindCode is invalid" / 0x40000015，资源也可能找不到。
 *
 * 本工具做四件事（不依赖 Python/解释器；由打包脚本用 host gcc 现场编译执行）：
 *   ① 清理 .pdata 全零占位条目 ② 按 BeginAddress 升序排序
 *   ③ 注册 Exception Directory（DataDirectory[3]）
 *   ④ .rsrc 存在时确保 Resource Directory（DataDirectory[2]）已注册
 * 仅修改 PE 头目录与 .pdata 节内容（在原 raw 空间内补零），不改变节布局/大小。
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    uint32_t begin;
    uint32_t end;
    uint32_t unwind;
} PdataEntry;

static uint16_t rd16(const unsigned char *p) {
    uint16_t v;
    memcpy(&v, p, 2);
    return v;
}
static uint32_t rd32(const unsigned char *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}
static void wr32(unsigned char *p, uint32_t v) {
    memcpy(p, &v, 4);
}

static int cmp_pdata(const void *a, const void *b) {
    const PdataEntry *x = (const PdataEntry *)a;
    const PdataEntry *y = (const PdataEntry *)b;
    if (x->begin < y->begin) return -1;
    if (x->begin > y->begin) return 1;
    return 0;
}

static int inside(size_t total, size_t off, size_t len) {
    return off <= total && len <= total - off;
}

static const unsigned char *find_section(const unsigned char *d, size_t total,
                                         size_t sec_off, unsigned nsec,
                                         const char *name, unsigned *sec_va,
                                         unsigned *sec_vsize, unsigned *sec_rsize,
                                         unsigned *sec_roff) {
    for (unsigned i = 0; i < nsec; i++) {
        size_t so = sec_off + (size_t)i * 40;
        if (!inside(total, so, 40)) return NULL;
        char nm[9];
        memcpy(nm, d + so, 8);
        nm[8] = 0;
        if (strcmp(nm, name) == 0) {
            *sec_vsize = rd32(d + so + 8);
            *sec_va = rd32(d + so + 12);
            *sec_rsize = rd32(d + so + 16);
            *sec_roff = rd32(d + so + 20);
            return d + so;
        }
    }
    return NULL;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "用法: fix-pe-pdata <exe>\n");
        return 2;
    }
    const char *path = argv[1];
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "fix-pe-pdata: 打不开 %s\n", path);
        return 1;
    }
    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return 1; }
    long fsz = ftell(f);
    if (fsz < 0x100) { fclose(f); fprintf(stderr, "fix-pe-pdata: 文件过小\n"); return 1; }
    size_t total = (size_t)fsz;
    unsigned char *d = (unsigned char *)malloc(total);
    if (!d) { fclose(f); return 1; }
    rewind(f);
    if (fread(d, 1, total, f) != total) { fclose(f); free(d); return 1; }
    fclose(f);

    if (total < 0x40 || d[0] != 'M' || d[1] != 'Z') {
        fprintf(stderr, "fix-pe-pdata: 不是 PE 文件（缺 MZ）\n");
        free(d);
        return 1;
    }
    uint32_t e = rd32(d + 0x3C);
    if (!inside(total, e, 24) || memcmp(d + e, "PE\0\0", 4) != 0) {
        fprintf(stderr, "fix-pe-pdata: PE 签名不匹配\n");
        free(d);
        return 1;
    }
    size_t coff = (size_t)e + 4;
    unsigned nsec = rd16(d + coff + 2);
    unsigned opt_size = rd16(d + coff + 16);
    size_t opt = coff + 20;
    if (!inside(total, opt, opt_size) || opt_size < 96) {
        fprintf(stderr, "fix-pe-pdata: Optional Header 越界\n");
        free(d);
        return 1;
    }
    unsigned magic = rd16(d + opt);
    size_t dd_off;
    if (magic == 0x20B) dd_off = 112;       /* PE32+ */
    else if (magic == 0x10B) dd_off = 96;   /* PE32 */
    else {
        fprintf(stderr, "fix-pe-pdata: 未知 Optional Header magic 0x%x\n", magic);
        free(d);
        return 1;
    }
    if (dd_off + 32 > opt_size) {
        fprintf(stderr, "fix-pe-pdata: DataDirectory 不足 4 项\n");
        free(d);
        return 1;
    }
    size_t dd = opt + dd_off;
    size_t sec_off = opt + opt_size;

    unsigned pdata_va = 0, pdata_vsize = 0, pdata_rsize = 0, pdata_roff = 0;
    const unsigned char *psec = find_section(d, total, sec_off, nsec, ".pdata",
                                             &pdata_va, &pdata_vsize, &pdata_rsize, &pdata_roff);
    unsigned rsrc_va = 0, rsrc_vsize = 0, rsrc_rsize = 0, rsrc_roff = 0;
    const unsigned char *rsec = find_section(d, total, sec_off, nsec, ".rsrc",
                                             &rsrc_va, &rsrc_vsize, &rsrc_rsize, &rsrc_roff);

    unsigned kept = 0, removed = 0;
    if (psec) {
        if (!inside(total, pdata_roff, pdata_rsize)) {
            fprintf(stderr, "fix-pe-pdata: .pdata raw 范围越界\n");
            free(d);
            return 1;
        }
        unsigned n = pdata_rsize / 12;
        PdataEntry *ents = (PdataEntry *)malloc((size_t)(n ? n : 1) * sizeof(PdataEntry));
        if (!ents) { free(d); return 1; }
        unsigned raw_n = 0;
        for (unsigned i = 0; i < n; i++) {
            const unsigned char *q = d + pdata_roff + (size_t)i * 12;
            PdataEntry en;
            en.begin = rd32(q);
            en.end = rd32(q + 4);
            en.unwind = rd32(q + 8);
            if (en.begin == 0 && en.end == 0 && en.unwind == 0) {
                removed++;
                continue;
            }
            ents[raw_n++] = en;
        }
        qsort(ents, raw_n, sizeof(PdataEntry), cmp_pdata);
        memset(d + pdata_roff, 0, pdata_rsize);
        for (unsigned i = 0; i < raw_n; i++) {
            unsigned char *q = d + pdata_roff + (size_t)i * 12;
            wr32(q, ents[i].begin);
            wr32(q + 4, ents[i].end);
            wr32(q + 8, ents[i].unwind);
        }
        kept = raw_n;
        wr32(d + dd + 3 * 8, pdata_va);
        wr32(d + dd + 3 * 8 + 4, kept * 12);
        free(ents);
    }

    if (rsec) {
        uint32_t rsz = rsrc_vsize < rsrc_rsize ? rsrc_vsize : rsrc_rsize;
        wr32(d + dd + 2 * 8, rsrc_va);
        wr32(d + dd + 2 * 8 + 4, rsz);
    }

    FILE *o = fopen(path, "wb");
    if (!o) {
        fprintf(stderr, "fix-pe-pdata: 无法写回 %s\n", path);
        free(d);
        return 1;
    }
    if (fwrite(d, 1, total, o) != total) {
        fclose(o); free(d);
        fprintf(stderr, "fix-pe-pdata: 写回不完整\n");
        return 1;
    }
    fclose(o);
    free(d);
    if (psec) {
        printf("[pe-fix] .pdata 条目 %u（清理全零 %u），已按 BeginAddress 排序并注册 Exception Directory", kept, removed);
    } else {
        printf("[pe-fix] 无 .pdata 节，跳过异常目录");
    }
    if (rsec) printf("；.rsrc Resource Directory 已注册");
    printf("\n");
    return 0;
}

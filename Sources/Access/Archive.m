#import "Archive.h"
#include <zlib.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <strings.h>

#define BB_IN (32 * 1024)
#define BB_OUT (64 * 1024)

typedef struct {
    FILE *file;
    int gzip;
    int finished;
    unsigned char inbuf[BB_IN];
    z_stream zs;
    unsigned char outbuf[BB_OUT];
    size_t outlen, outpos;
} BBStream;

static int bb_open(BBStream *stream, const char *path) {
    memset(stream, 0, sizeof(*stream));
    stream->file = fopen(path, "rb");
    if (!stream->file) { return 0; }

    unsigned char magic[2] = {0, 0};
    size_t got = fread(magic, 1, 2, stream->file);
    fseek(stream->file, 0, SEEK_SET);
    stream->gzip = (got == 2 && magic[0] == 0x1f && magic[1] == 0x8b);

    if (stream->gzip) {
        if (inflateInit2(&stream->zs, 15 + 16) != Z_OK) {
            fclose(stream->file);
            stream->file = NULL;
            return 0;
        }
    }
    return 1;
}

static void bb_close(BBStream *stream) {
    if (stream->gzip) { inflateEnd(&stream->zs); }
    if (stream->file) { fclose(stream->file); }
    stream->file = NULL;
}

/// 读最多 want 字节；返回实际读到的。0 表示到头。
static size_t bb_read(BBStream *stream, unsigned char *dst, size_t want) {
    if (!stream->gzip) {
        return fread(dst, 1, want, stream->file);
    }

    size_t got = 0;
    while (got < want) {
        if (stream->outpos < stream->outlen) {
            size_t n = stream->outlen - stream->outpos;
            if (n > want - got) { n = want - got; }
            memcpy(dst + got, stream->outbuf + stream->outpos, n);
            stream->outpos += n;
            got += n;
            continue;
        }
        if (stream->finished) { break; }

        if (stream->zs.avail_in == 0) {
            size_t n = fread(stream->inbuf, 1, BB_IN, stream->file);
            if (n == 0) { stream->finished = 1; break; }
            stream->zs.next_in = stream->inbuf;
            stream->zs.avail_in = (uInt)n;
        }

        stream->zs.next_out = stream->outbuf;
        stream->zs.avail_out = BB_OUT;
        int status = inflate(&stream->zs, Z_NO_FLUSH);
        stream->outlen = BB_OUT - stream->zs.avail_out;
        stream->outpos = 0;

        if (status == Z_STREAM_END) {
            stream->finished = 1;
        } else if (status != Z_OK) {
            stream->finished = 1;
        }
        if (stream->outlen == 0 && stream->finished) { break; }
    }
    return got;
}

static int bb_skip(BBStream *stream, unsigned long long count) {
    unsigned char scratch[8192];
    while (count > 0) {
        size_t chunk = count > sizeof(scratch) ? sizeof(scratch) : (size_t)count;
        size_t got = bb_read(stream, scratch, chunk);
        if (got == 0) { return 0; }
        count -= got;
    }
    return 1;
}

static NSString *bb_trim(NSString *text) {
    if (!text) { return nil; }
    return [text stringByTrimmingCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"\0\n\r "]];
}

/// 只收真正可能带硬件标识的那几类。
///
/// 之前放得太宽（所有 .plist/.txt），结果 sysdiagnose 前 250 份全是
/// FileProvider 的 NSKeyedArchiver plist，摊出来是 `{`、`<FPDomain:0x…>`
/// 这种垃圾，把 ioreg 挤出了配额。
static int bb_wanted(const char *name) {
    if (!name || !name[0]) { return 0; }

    // 1) ioreg / 设备树：面板、相机模组这些标识就在这里
    if (strcasestr(name, "ioreg") != NULL) { return 1; }
    if (strcasestr(name, "IODeviceTree") != NULL) { return 1; }
    if (strcasestr(name, "IOService") != NULL) { return 1; }
    if (strcasestr(name, "DeviceTree") != NULL) { return 1; }

    // 2) 电池：每天的 Analytics
    const char *base = strrchr(name, '/');
    base = base ? base + 1 : name;
    if (strncmp(base, "Analytics-", 10) == 0) { return 1; }

    // 3) 机型与系统
    if (strcasecmp(base, "SystemVersion.txt") == 0) { return 1; }
    if (strcasestr(base, "sysdiagnose.log") != NULL) { return 1; }

    return 0;
}

NSDictionary<NSString *, NSData *> *BBExtractArchiveAtPath(NSString *path,
                                                           NSUInteger maxEntryBytes,
                                                           NSUInteger maxTotalBytes,
                                                           NSUInteger maxFiles) {
    if (path.length == 0) { return nil; }

    BBStream stream;
    if (!bb_open(&stream, path.UTF8String)) { return nil; }

    NSMutableDictionary<NSString *, NSData *> *files = [NSMutableDictionary dictionary];
    NSUInteger total = 0;
    BOOL sawHeader = NO;
    NSString *longName = nil;

    while (files.count < maxFiles) {
        unsigned char header[512];
        size_t got = bb_read(&stream, header, 512);
        if (got < 512) { break; }
        if (header[0] == 0) { break; }                 // 归档结束
        if (memcmp(header + 257, "ustar", 5) != 0) {   // 不是 tar，别再猜
            if (!sawHeader) { bb_close(&stream); return nil; }
            break;
        }
        sawHeader = YES;

        char nameBuffer[101] = {0};
        memcpy(nameBuffer, header, 100);
        char sizeBuffer[13] = {0};
        memcpy(sizeBuffer, header + 124, 12);
        char prefixBuffer[156] = {0};
        memcpy(prefixBuffer, header + 345, 155);
        char type = (char)header[156];
        unsigned long long size = strtoull(sizeBuffer, NULL, 8);

        NSString *name = bb_trim([NSString stringWithUTF8String:nameBuffer]) ?: @"";
        NSString *prefix = bb_trim([NSString stringWithUTF8String:prefixBuffer]);
        if (prefix.length > 0) { name = [prefix stringByAppendingPathComponent:name]; }

        if (type == 'L') {   // GNU 长文件名
            NSMutableData *payload = [NSMutableData dataWithLength:(NSUInteger)MIN(size, (unsigned long long)4096)];
            size_t read = bb_read(&stream, payload.mutableBytes, payload.length);
            payload.length = read;
            longName = bb_trim([[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding]);
            unsigned long long pad = (512 - (size % 512)) % 512;
            if (!bb_skip(&stream, pad)) { break; }
            continue;
        }
        if (longName.length > 0) { name = longName; longName = nil; }

        BOOL plain = (type == '0' || type == 0);
        BOOL keep = plain && size > 0
            && size <= maxEntryBytes
            && total + size <= maxTotalBytes
            && name.length > 0
            && bb_wanted(name.UTF8String);

        if (keep) {
            NSMutableData *content = [NSMutableData dataWithLength:(NSUInteger)size];
            if (bb_read(&stream, content.mutableBytes, (size_t)size) != (size_t)size) { break; }
            files[name] = content;
            total += (NSUInteger)size;
        } else {
            if (!bb_skip(&stream, size)) { break; }
        }

        unsigned long long pad = (512 - (size % 512)) % 512;
        if (!bb_skip(&stream, pad)) { break; }
    }

    bb_close(&stream);
    return sawHeader ? files : nil;
}

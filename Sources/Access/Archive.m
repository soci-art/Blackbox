#import "Archive.h"
#include <zlib.h>
#include <string.h>
#include <stdlib.h>

static NSData *BBGunzip(NSData *input) {
    if (input.length < 18) { return nil; }
    const unsigned char *bytes = input.bytes;
    if (!(bytes[0] == 0x1f && bytes[1] == 0x8b)) { return nil; }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    // 15 + 16 = 最大窗口 + gzip 头（不是 zlib 头）
    if (inflateInit2(&stream, 15 + 16) != Z_OK) { return nil; }

    stream.next_in = (Bytef *)bytes;
    stream.avail_in = (uInt)input.length;

    const NSUInteger chunk = 1 << 16;
    unsigned char *buffer = malloc(chunk);
    if (!buffer) { inflateEnd(&stream); return nil; }

    NSMutableData *output = [NSMutableData dataWithCapacity:input.length * 4];
    int status = Z_OK;
    while (status != Z_STREAM_END) {
        stream.next_out = buffer;
        stream.avail_out = (uInt)chunk;
        status = inflate(&stream, Z_NO_FLUSH);
        if (status != Z_OK && status != Z_STREAM_END) { break; }
        NSUInteger produced = chunk - stream.avail_out;
        if (produced > 0) { [output appendBytes:buffer length:produced]; }
        if (status == Z_OK && produced == 0 && stream.avail_in == 0) { break; }
    }

    free(buffer);
    inflateEnd(&stream);
    return status == Z_STREAM_END ? output : nil;
}

static BOOL BBLooksLikeTar(NSData *data) {
    if (data.length < 512) { return NO; }
    const unsigned char *p = data.bytes;
    return memcmp(p + 257, "ustar", 5) == 0;
}

static NSString *BBTrim(NSString *text) {
    if (!text) { return nil; }
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\0\n\r "]];
}

static NSDictionary<NSString *, NSData *> *BBUntar(NSData *data) {
    if (!BBLooksLikeTar(data)) { return nil; }
    NSMutableDictionary<NSString *, NSData *> *files = [NSMutableDictionary dictionary];
    const unsigned char *p = data.bytes;
    const NSUInteger total = data.length;
    NSUInteger offset = 0;
    NSString *longName = nil;

    while (offset + 512 <= total) {
        const unsigned char *header = p + offset;
        if (header[0] == 0) { break; }   // 归档结束

        char nameBuffer[101] = {0};
        memcpy(nameBuffer, header, 100);
        char sizeBuffer[13] = {0};
        memcpy(sizeBuffer, header + 124, 12);
        char prefixBuffer[156] = {0};
        memcpy(prefixBuffer, header + 345, 155);
        char type = (char)header[156];
        unsigned long long size = strtoull(sizeBuffer, NULL, 8);

        NSString *name = BBTrim([NSString stringWithUTF8String:nameBuffer]) ?: @"";
        NSString *prefix = BBTrim([NSString stringWithUTF8String:prefixBuffer]);
        if (prefix.length > 0) { name = [prefix stringByAppendingPathComponent:name]; }

        offset += 512;
        if (offset > total) { break; }
        if (size > total - offset) { break; }

        // GNU 长文件名：内容就是下一项的完整名字
        if (type == 'L') {
            NSData *payload = [data subdataWithRange:NSMakeRange(offset, (NSUInteger)size)];
            longName = BBTrim([[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding]);
            offset += ((NSUInteger)size + 511) / 512 * 512;
            continue;
        }
        if (longName.length > 0) { name = longName; longName = nil; }

        if ((type == '0' || type == 0) && name.length > 0) {
            NSData *content = [data subdataWithRange:NSMakeRange(offset, (NSUInteger)size)];
            if (content.length > 0) { files[name] = content; }
        }
        offset += ((NSUInteger)size + 511) / 512 * 512;
    }
    return files.count > 0 ? files : nil;
}

NSDictionary<NSString *, NSData *> *BBExpandArchive(NSData *data) {
    if (!data || data.length == 0) { return nil; }

    if (BBLooksLikeTar(data)) { return BBUntar(data); }

    NSData *inflated = BBGunzip(data);
    if (inflated.length > 0) { return BBUntar(inflated); }
    return nil;
}

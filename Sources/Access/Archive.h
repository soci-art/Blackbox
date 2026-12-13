#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 流式解 sysdiagnose 的 `.tar.gz`。
///
/// 为什么不是「解压到内存再拆」：sysdiagnose 压缩后几十到几百 MB，解压后能到
/// 上 GB。一次性 inflate 会把进程撑爆（jetsam），还会把整台机器拖进内存压力。
///
/// 所以这里边 inflate 边读 tar 头，只把关心的、体积可控的条目取出来：
/// - 单个条目不超过 `maxEntryBytes`
/// - 全部不超过 `maxTotalBytes`
/// - 最多 `maxFiles` 份
/// 其余一律 skip（照样要走完解压流，但不落内存）。
///
/// 返回 `包内路径 -> 内容`；不是归档、或打不开都返回 nil。
NSDictionary<NSString *, NSData *> *_Nullable BBExtractArchiveAtPath(NSString *path,
                                                                     NSUInteger maxEntryBytes,
                                                                     NSUInteger maxTotalBytes,
                                                                     NSUInteger maxFiles);

NS_ASSUME_NONNULL_END

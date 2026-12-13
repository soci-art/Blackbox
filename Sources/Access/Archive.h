#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 解 sysdiagnose 的压缩形态：`gzip` 解压 + `tar` 拆包。
///
/// 系统「分析数据」里那份 sysdiagnose 落盘是 `.tar.gz`，app 自己不解就没有后面
/// 的字段可读。这里只做两件最小的事：
/// - gzip 用 zlib 的 `inflateInit2(15 + 16)`（gzip 头，不是 zlib 头）；
/// - tar 按 512 字节块走 ustar，处理普通文件、目录、GNU 长文件名。
///
/// 返回 `路径 -> 文件内容`；不是归档就返回 nil。
NSDictionary<NSString *, NSData *> *_Nullable BBExpandArchive(NSData *data);

NS_ASSUME_NONNULL_END

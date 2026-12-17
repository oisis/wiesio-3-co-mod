//! sha256, crc32 and raw deflate decompression for the launcher, from Zig's standard library (plain C has none of
//! them). Built as one object per target by tools/build.sh and linked into the C programs.
const std = @import("std");

export fn w3c_sha256(data: [*]const u8, len: usize, out: *[32]u8) void {
    std.crypto.hash.sha2.Sha256.hash(data[0..len], out, .{});
}

export fn w3c_crc32(data: [*]const u8, len: usize) u32 {
    return std.hash.Crc32.hash(data[0..len]);
}

/// Decompress one raw deflate stream (a zip member) into dst. Returns the bytes written, or SIZE_MAX on any error
/// (dst too small included).
export fn w3c_inflate(src: [*]const u8, src_len: usize, dst: [*]u8, dst_cap: usize) usize {
    const flate = std.compress.flate;
    var in: std.Io.Reader = .fixed(src[0..src_len]);
    var out: std.Io.Writer = .fixed(dst[0..dst_cap]);
    var window: [flate.max_window_len]u8 = undefined;
    var stream: flate.Decompress = .init(&in, .raw, &window);
    return stream.reader.streamRemaining(&out) catch std.math.maxInt(usize);
}

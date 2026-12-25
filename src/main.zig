const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;

// Chip8 Constants
const mem_size = 4096;
const register_count = 16;
const start_address = 0x200;
const stack_depth = 16;
const key_count = 16;
const display_width = 64;
const display_height = 32;

/// Chip8 main struct
const Chip8 = struct {
    /// 4KB RAM (0x000 to 0xFFF)
    memory: [mem_size]u8 = @splat(0),
    v: [register_count]u8 = @splat(0),
    I: u16 = 0,
    pc: u16 = start_address,
    stack: [stack_depth]u16 = @splat(0),
    sp: u8 = 0,
    delay_timer: u8 = 0,
    sound_timer: u8 = 0,
    keypad: [key_count]bool = @splat(false),
    display: [display_width * display_height]bool = @splat(false),

    pub fn new() Chip8 {
        const chip8: Chip8 = .{};
        return chip8;
    }

    pub fn loadROM(self: *Chip8, io: Io, file_path: []const u8) !void {
        const rom_file = try Dir.cwd().openFile(io, file_path, .{});
        defer rom_file.close(io);

        const rom_length = try rom_file.length(io);

        const max_permitted_rom_size = self.memory.len - start_address;
        if (rom_length == 0 or rom_length > max_permitted_rom_size) {
            return error.ROMSizeExceedsMemory;
        }

        var file_reader = rom_file.reader(io, &.{});
        try file_reader.interface.readSliceAll(
            self.memory[start_address..(start_address + rom_length)],
        );

        self.pc = start_address;
    }
};

pub fn main(init: std.process.Init) !void {
    var chip8 = Chip8.new();
    try chip8.loadROM(init.io, "roms/Paddles.ch8");
}

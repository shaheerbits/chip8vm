const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;

const testing = std.testing;

// Chip8 Constants
const mem_size = 4096;
const register_count = 16;
const start_address = 0x200;
const stack_depth = 16;
const key_count = 16;
const display_width = 64;
const display_height = 32;
const fontset_size = 80;

pub const fontset = [fontset_size]u8{
    0xF0, 0x90, 0x90, 0x90, 0xF0, // 0
    0x20, 0x60, 0x20, 0x20, 0x70, // 1
    0xF0, 0x10, 0xF0, 0x80, 0xF0, // 2
    0xF0, 0x10, 0xF0, 0x10, 0xF0, // 3
    0x90, 0x90, 0xF0, 0x10, 0x10, // 4
    0xF0, 0x80, 0xF0, 0x10, 0xF0, // 5
    0xF0, 0x80, 0xF0, 0x90, 0xF0, // 6
    0xF0, 0x10, 0x20, 0x40, 0x40, // 7
    0xF0, 0x90, 0xF0, 0x90, 0xF0, // 8
    0xF0, 0x90, 0xF0, 0x10, 0xF0, // 9
    0xF0, 0x90, 0xF0, 0x90, 0x90, // A
    0xE0, 0x90, 0xE0, 0x90, 0xE0, // B
    0xF0, 0x80, 0x80, 0x80, 0xF0, // C
    0xE0, 0x90, 0x90, 0x90, 0xE0, // D
    0xF0, 0x80, 0xF0, 0x80, 0xF0, // E
    0xF0, 0x80, 0xF0, 0x80, 0x80, // F
};

const Nibbles = struct {
    n0: u4,
    n1: u4,
    n2: u4,
    n3: u4,

    pub fn getNn(self: *const Nibbles) u8 {
        return @as(u8, self.n2) << 4 | self.n3;
    }

    pub fn getNnn(self: *const Nibbles) u16 {
        return @as(u16, self.n1) << 8 | self.getNn();
    }
};

/// Chip8 main struct
const Chip8 = struct {
    /// 4KB RAM (0x000 to 0xFFF)
    memory: [mem_size]u8 = @splat(0),
    v: [register_count]u8 = @splat(0),
    i: u16 = 0,
    pc: u16 = start_address,
    stack: [stack_depth]u16 = @splat(0),
    sp: u8 = 0,
    delay_timer: u8 = 0,
    sound_timer: u8 = 0,
    keypad: [key_count]bool = @splat(false),
    display: [display_width * display_height]bool = @splat(false),

    pub fn new() Chip8 {
        var chip8: Chip8 = .{};
        @memcpy(chip8.memory[0x050..(0x050 + fontset_size)], &fontset);
        return chip8;
    }

    pub fn reset(self: *Chip8) void {
        self.* = .{
            .memory = @splat(0),
            .delay_timer = 0,
            .sound_timer = 0,
            .i = 0,
            .v = @splat(0),
            .pc = start_address,
            .stack = @splat(0),
            .sp = 0,
            .keypad = @splat(false),
            .display = @splat(false),
        };

        @memcpy(self.memory[0x050..(0x050 + fontset_size)], &fontset);
    }

    pub fn loadROM(self: *Chip8, io: Io, file_path: []const u8) !void {
        self.reset();

        const rom_file = try Dir.cwd().openFile(io, file_path, .{});
        defer rom_file.close(io);

        const rom_length = try rom_file.length(io);

        const max_permitted_rom_size = self.memory.len - start_address;
        if (rom_length == 0 or rom_length > max_permitted_rom_size) {
            return error.InvalidROMSize;
        }

        var file_reader = rom_file.reader(io, &.{});
        try file_reader.interface.readSliceAll(
            self.memory[start_address..(start_address + rom_length)],
        );
    }

    pub fn fetchOpcode(self: *Chip8) !u16 {
        if (self.pc >= mem_size - 1) return error.InvalidMemoryAccess;
        const opcode_start = self.memory[self.pc];
        const opcode_end = self.memory[self.pc + 1];
        const opcode: u16 = (@as(u16, opcode_start) << 8) | opcode_end;
        self.pc += 2;
        return opcode;
    }

    pub fn decodeOpcode(opcode: u16) Nibbles {
        const nibbles: Nibbles = .{
            .n0 = @intCast((opcode & 0xF000) >> 12),
            .n1 = @intCast((opcode & 0x0F00) >> 8),
            .n2 = @intCast((opcode & 0x00F0) >> 4),
            .n3 = @intCast(opcode & 0x000F),
        };

        return nibbles;
    }

    pub fn executeOpcode(self: *Chip8, opcode: u16) !void {
        const nibbles = Chip8.decodeOpcode(opcode);
        const nn = nibbles.getNn();
        const nnn = nibbles.getNnn();

        switch (nibbles.n0) {
            0x6 => {
                self.v[nibbles.n1] = nn;
            },
            0x7 => {
                self.v[nibbles.n1] +%= nn;
            },
            0xA => {
                self.i = nnn;
            },
            0x1 => {
                self.pc = nnn;
            },
            0x3, 0x4 => {
                if ((self.v[nibbles.n1] == nn) == (nibbles.n0 == 0x3)) self.pc += 2;
            },
            0x5, 0x9 => {
                if (nibbles.n3 != 0) return error.UnknownOpcode;
                if ((self.v[nibbles.n1] == self.v[nibbles.n2]) == (nibbles.n0 == 0x5)) self.pc += 2;
            },
            0x2 => {
                if (self.sp >= stack_depth) return error.StackOverflow;
                self.stack[self.sp] = self.pc;
                self.sp += 1;
                self.pc = nnn;
            },
            0x0 => {
                if (opcode == 0x00EE) {
                    if (self.sp == 0) return error.StackUnderflow;
                    self.sp -= 1;
                    self.pc = self.stack[self.sp];
                } else {
                    return error.UnknownOpcode;
                }
            },
            0x8 => {
                switch (nibbles.n3) {
                    0 => {
                        self.v[nibbles.n1] = self.v[nibbles.n2];
                    },
                    1 => {
                        self.v[nibbles.n1] |= self.v[nibbles.n2];
                    },
                    else => {
                        return error.UnknownOpcode;
                    },
                }
            },
            else => {
                return error.UnknownOpcode;
            },
        }
    }
};

test "opcode execute" {
    var chip8 = Chip8.new();
    try chip8.loadROM(testing.io, "roms/Paddles.ch8");

    try testing.expectEqual(chip8.pc, 0x200);

    chip8.v[0] = 0b1010;
    chip8.v[1] = 0b1100;

    chip8.pc += 2;
    try chip8.executeOpcode(0x8011);

    try testing.expectEqual(chip8.v[0], 0b1110);

    chip8.pc += 2;
    try testing.expectError(error.UnknownOpcode, chip8.executeOpcode(0x812B));
}

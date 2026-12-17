#!/usr/bin/env python3
"""街OSの素材ジェネレータ（仮アート）。
出力先: build/assets/
  bg_tiles.bin   BG1 4bpp タイル
  bg_map.bin     64x64 タイルマップ（SNES VRAM順 = 32x32画面を TL,TR,BL,BR）
  attr.bin       64x64 属性マップ（行優先, 1byte/タイル）
  bg_pal.bin     BGパレット x5 (CGRAM 0-79)
  obj_tiles.bin  OBJ 4bpp タイル（幅16タイルのシート）
  obj_pal.bin    OBJパレット (CGRAM 128-143)
  doors.bin      ドア位置テーブル (tx,ty) x NUM_DOORS
  level.inc      WLA-DX 用定数
本物のアートに差し替える時は、このスクリプトの tile / sprite 定義を置き換えるだけでOK。
"""
import os, sys

OUT = sys.argv[1] if len(sys.argv) > 1 else "build/assets"
os.makedirs(OUT, exist_ok=True)

MAP_W = MAP_H = 64

# ---- 属性値 --------------------------------------------------------
A_WALK, A_SOLID, A_DOOR = 0x00, 0x01, 0x80   # ドアは 0x80 + ドアID


def rgb(r, g, b):
    return (r >> 3) | ((g >> 3) << 5) | ((b >> 3) << 10)


def enc_tile(px):
    """8x8 (index 0-15) -> SNES 4bpp 32bytes"""
    out = bytearray()
    for pair in (0, 2):
        for y in range(8):
            for bp in (pair, pair + 1):
                b = 0
                for x in range(8):
                    b |= ((px[y][x] >> bp) & 1) << (7 - x)
                out.append(b)
    return bytes(out)


def parse(rows):
    return [[int(c, 16) for c in r] for r in rows]


# ---- BGタイル (0=道路 ... ) ----------------------------------------
T_ROAD, T_PAVE, T_GRASS, T_FLOWER, T_WALL, T_WINDOW, T_ROOF, T_EDGE, T_DOOR = range(9)

BG_TILES = [
    # road
    ["00000000", "00000100", "00000000", "10000000",
     "00000000", "00001000", "00000000", "01000000"],
    # pavement (レンガ)
    ["22232222", "22232222", "33333333", "22222322",
     "22222322", "33333333", "22232222", "22232222"],
    # grass
    ["44444444", "44544444", "44444444", "44444454",
     "44444444", "45444444", "44444444", "44444544"],
    # flower grass
    ["44444444", "44676444", "44767444", "44676444",
     "44444444", "44444444", "44444444", "44444444"],
    # wall
    ["11111112", "11111112", "11111112", "11111112",
     "11111112", "11111112", "11111112", "22222222"],
    # window wall
    ["11111112", "12222212", "12555512", "12555512",
     "12555512", "12222212", "11111112", "22222222"],
    # roof
    ["33333333", "33333333", "44444444", "33333333",
     "33333333", "44444444", "33333333", "33333333"],
    # roof edge (上端)
    ["77777777", "33333333", "33333333", "44444444",
     "33333333", "33333333", "44444444", "33333333"],
    # door
    ["77777777", "76666667", "76666667", "76666667",
     "76666867", "76666667", "76666667", "76666667"],
]

# パレット: 0=地形, 1..4=建物（屋根・アクセント色違い）
def pal(colors):
    p = list(colors) + [(0, 0, 0)] * (16 - len(colors))
    return p

PAL_TERRAIN = pal([
    (150, 150, 140), (125, 125, 115),   # 0 road, 1 road dark
    (245, 225, 228), (205, 170, 175),   # 2 pavement, 3 line
    (140, 210, 150), (90, 170, 110),    # 4 grass, 5 grass dark
    (255, 255, 255), (240, 130, 160),   # 6/7 flower
])


def bld_pal(wall, shade, roof, roofd, accent):
    return pal([(0, 0, 0), wall, shade, roof, roofd,
                (110, 200, 210), (50, 50, 70), (30, 30, 50), accent])


BLD_PALS = [
    bld_pal((235, 240, 245), (150, 170, 190), (220, 70, 70), (170, 40, 50), (255, 220, 60)),    # 1 radio
    bld_pal((240, 215, 160), (190, 150, 90), (235, 150, 50), (190, 110, 30), (255, 240, 120)),  # 2 burger
    bld_pal((225, 235, 245), (140, 165, 200), (70, 170, 180), (40, 130, 140), (230, 70, 70)),   # 3 calc
    bld_pal((230, 235, 240), (140, 150, 170), (70, 90, 200), (40, 60, 150), (240, 80, 90)),     # 4 police
]
BG_PALS = [PAL_TERRAIN] + BLD_PALS

# ---- マップ生成 ----------------------------------------------------
tile = [[(T_PAVE, 0)] * MAP_W for _ in range(MAP_H)]       # (tile, palette)
attr = [[A_WALK] * MAP_W for _ in range(MAP_H)]


def fill(x, y, w, h, t, p=0, a=None):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            tile[yy][xx] = (t, p)
            if a is not None:
                attr[yy][xx] = a


doors = []


def building(x, y, w, h, p, door=True):
    """x,y,w,h はタイル単位。下端中央に2タイル幅のドア。"""
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            if yy == y:
                t = T_EDGE
            elif yy < y + 3:
                t = T_ROOF
            elif yy == y + h - 1:
                t = T_WALL
            else:
                t = T_WINDOW if (yy - y) % 2 == 0 and 1 < xx - x < w - 2 and (xx - x) % 2 == 0 else T_WALL
            tile[yy][xx] = (t, p)
            attr[yy][xx] = A_SOLID
    if door:
        did = len(doors)
        dx = x + w // 2 - 1
        dy = y + h - 1
        for xx in (dx, dx + 1):
            tile[dy][xx] = (T_DOOR, p)
            attr[dy][xx] = A_DOOR + did
        doors.append((dx, dy))


# 道路
fill(24, 0, 10, MAP_H, T_ROAD, 0)
fill(0, 40, MAP_W, 8, T_ROAD, 0)
# 緑地
for (gx, gy, gw, gh) in [(3, 20, 6, 2), (36, 22, 4, 2), (14, 33, 8, 2), (50, 34, 8, 2), (4, 56, 3, 3)]:
    fill(gx, gy, gw, gh, T_GRASS, 0)
    for xx in range(gx, gx + gw, 2):
        tile[gy][xx] = (T_FLOWER, 0)

# 建物（ドアID順 = 配列順）
building(10, 18, 10, 9, 1)      # 0: ラジオ局
building(8, 50, 8, 8, 2)        # 1: ハンバーガー屋
building(40, 8, 10, 8, 3)       # 2: 電卓ビル（ツール/設定）
building(42, 29, 8, 8, 4)       # 3: 交番（接続状態）
building(3, 6, 8, 10, 3, door=False)   # 飾りビル
building(52, 50, 8, 8, 1, door=False)  # 飾りビル

# 外周は通行不可（茂み）
for i in range(MAP_W):
    for j in (0, 1, MAP_H - 2, MAP_H - 1):
        tile[j][i] = (T_FLOWER, 0)
        attr[j][i] = A_SOLID
for j in range(MAP_H):
    for i in (0, 1, MAP_W - 2, MAP_W - 1):
        tile[j][i] = (T_FLOWER, 0)
        attr[j][i] = A_SOLID

START_TX, START_TY = 28, 43   # 道路の交差点付近

# ---- BG出力 ---------------------------------------------------------
with open(f"{OUT}/bg_tiles.bin", "wb") as f:
    for t in BG_TILES:
        f.write(enc_tile(parse(t)))

words = bytearray()
for sy in (0, 1):
    for sx in (0, 1):
        for ty in range(32):
            for tx in range(32):
                t, p = tile[sy * 32 + ty][sx * 32 + tx]
                w = t | (p << 10)
                words += bytes((w & 0xFF, w >> 8))
open(f"{OUT}/bg_map.bin", "wb").write(words)

open(f"{OUT}/attr.bin", "wb").write(bytes(v for row in attr for v in row))

cg = bytearray()
for p in BG_PALS:
    for (r, g, b) in p:
        c = rgb(r, g, b)
        cg += bytes((c & 0xFF, c >> 8))
open(f"{OUT}/bg_pal.bin", "wb").write(cg)

open(f"{OUT}/doors.bin", "wb").write(bytes(v for d in doors for v in d))

# ---- スプライト ----------------------------------------------------
# 16x16 プレイヤー。0=透明 1=輪郭 2=肌 3=帽子 4=服 5=ズボン 6=靴 7=髪
HEAD_DOWN = [
    "....11111111....", "...1333333331...", "...1333333331...", "...1122222211...",
    "...1212222121...", "...1222222221...", "....11222211....",
]
HEAD_UP = [
    "....11111111....", "...1333333331...", "...1333333331...", "...1777777771...",
    "...1777777771...", "...1777777771...", "....11777711....",
]
BODY_FB = [
    "...1444444441...", "..124444444421..", "..124444444421..",
    "...1144444411...", "....15555551....",
]
LEGS_FB = {
    0: ["....15511551....", "....15511551....", "....16611661....", "....11111111...."],
    1: ["....15511551....", "....15511661....", "....16611111....", "....11111......."],
    2: ["....15511551....", "....16611551....", "....11111661....", ".......11111...."],
}
HEAD_L = [
    "....1111111.....", "...133333331....", "...133333331....", "...122223331....",
    "...121222331....", "...122222221....", "....12222221....",
]
BODY_L = [
    "....14444441....", "...124444441....", "...124444441....",
    "....14444441....", "....15555551....",
]
LEGS_L = {
    0: ["....15555551....", "....15555551....", "....16666661....", "....11111111...."],
    1: ["....15555551....", "...155115551....", "...1661..1661...", "...1111..1111..."],
    2: ["....15555551....", "....155511551...", ".....1661.1661..", ".....1111.1111.."],
}
mirror = lambda rows: [r[::-1] for r in rows]


def frame(head, body, legs):
    rows = head + body + legs
    assert len(rows) == 16 and all(len(r) == 16 for r in rows), rows
    return [[int(c) if c != "." else 0 for c in r] for r in rows]


FRAMES = []   # face: 0=下 1=上 2=左 3=右 ; k: 0=立ち 1,2=歩き
for k in range(3):
    FRAMES.append(frame(HEAD_DOWN, BODY_FB, LEGS_FB[k]))
for k in range(3):
    FRAMES.append(frame(HEAD_UP, BODY_FB, LEGS_FB[k]))
for k in range(3):
    FRAMES.append(frame(HEAD_L, BODY_L, LEGS_L[k]))
for k in range(3):
    FRAMES.append(frame(mirror(HEAD_L), mirror(BODY_L), [r[::-1] for r in LEGS_L[k]]))

FONT = {
    "0": "111101101101111", "1": "010110010010111", "2": "111001111100111",
    "3": "111001111001111", "4": "101101111001001", "5": "111100111001111",
    "6": "111100111101111", "7": "111001001001001", "8": "111101111101111",
    "9": "111101111001111", "-": "000000111000000",
}


def glyph(ch):
    g = [[9] * 8 for _ in range(8)]
    for i, bit in enumerate(FONT[ch]):
        if bit == "1":
            g[1 + i // 3][2 + i % 3] = 8
    return g


SHEET_W, SHEET_H = 128, 40
sheet = [[0] * SHEET_W for _ in range(SHEET_H)]
for f, img in enumerate(FRAMES):
    ox, oy = (f % 8) * 16, (f // 8) * 16
    for y in range(16):
        for x in range(16):
            sheet[oy + y][ox + x] = img[y][x]
for n, ch in enumerate("0123456789-"):
    g = glyph(ch)
    for y in range(8):
        for x in range(8):
            sheet[32 + y][n * 8 + x] = g[y][x]

obj = bytearray()
for ty in range(SHEET_H // 8):
    for tx in range(SHEET_W // 8):
        obj += enc_tile([[sheet[ty * 8 + y][tx * 8 + x] for x in range(8)] for y in range(8)])
open(f"{OUT}/obj_tiles.bin", "wb").write(obj)

OBJ_PAL = pal([(0, 0, 0), (40, 30, 40), (255, 212, 165), (250, 250, 250), (220, 50, 50),
               (60, 60, 160), (110, 70, 60), (120, 80, 50), (255, 255, 255), (50, 50, 90)])
cg = bytearray()
for (r, g, b) in OBJ_PAL:
    c = rgb(r, g, b)
    cg += bytes((c & 0xFF, c >> 8))
open(f"{OUT}/obj_pal.bin", "wb").write(cg)

# フレーム番号 -> OBJ タイル番号 (16x16, シート幅16タイル)
frame_tiles = bytes((f // 8) * 32 + (f % 8) * 2 for f in range(12))
open(f"{OUT}/frame_tile.bin", "wb").write(frame_tiles)

with open(f"{OUT}/level.inc", "w") as f:
    f.write(f".define START_X {START_TX * 8 - 0}\n")
    f.write(f".define START_Y {START_TY * 8 - 1}\n")
    f.write(f".define NUM_DOORS {len(doors)}\n")

print("assets ok: doors =", doors, "obj bytes =", len(obj))

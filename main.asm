;==============================================================
; SFC 街OS — Part A : 街の歩行エンジン (WLA-DX / 65816, HiROM)
;
;  - Mode1 / BG1 = 64x64タイル(512x512px)の街マップ（スクロール）
;  - OBJ        = 主人公(16x16, 4方向x3フレーム) + HUD数字(8x8)
;  - 8方向移動 / Y or B でダッシュ / 足元4点の属性判定（壁ずり移動）
;  - ドア属性($80+ID)に入る → フェードアウト → EnterBuilding → 戻る
;
;  EnterBuilding が「建物に入る」フック。ここに
;  ダウンロード一覧・ゲーム起動などの画面遷移を繋げていく。
;==============================================================

.HIROM
.MEMORYMAP
    SLOTSIZE $10000
    DEFAULTSLOT 0
    SLOT 0 $0000
.ENDME
.ROMBANKSIZE $10000
.ROMBANKS 2
.BASE $C0


.SNESHEADER
    ID "SNES"
    NAME "SFC TOWN OS DEMO     "
    HIROM
    SLOWROM
    CARTRIDGETYPE $00
    ROMSIZE $07
    SRAMSIZE $00
    COUNTRY $00
    LICENSEECODE $00
    VERSION $00
.ENDSNES

.SNESNATIVEVECTOR
    COP EmptyHandler
    BRK EmptyHandler
    ABORT EmptyHandler
    NMI NmiHandler
    IRQ EmptyHandler
.ENDNATIVEVECTOR

.SNESEMUVECTOR
    COP EmptyHandler
    ABORT EmptyHandler
    NMI EmptyHandler
    RESET Reset
    IRQBRK EmptyHandler
.ENDEMUVECTOR

.include "build/assets/level.inc"

;--------------------------------------------------------------
; 定数・RAM
;--------------------------------------------------------------
.define OAMBUF $0200            ; OAMシャドウ (544 bytes)

.ENUM $0100
nmi_flag    dw
joy         dw                  ; $4218 (B Y Sel Sta U D L R A X L R ....)
px          dw                  ; 主人公スプライト左上のワールド座標
py          dw
cx          dw                  ; 衝突判定用の候補座標
cy          dw
mdx         dw                  ; 移動方向 (-1/0/1)
mdy         dw
spd         dw
cnt         dw
face        dw                  ; 0=下 1=上 2=左 3=右
anim        dw                  ; 0..3
anim_cnt    dw
moving      dw
cam_x       dw
cam_y       dw
last_door   dw                  ; $FFFF = まだ入っていない
enter_cnt   dw                  ; 入った回数 (mod 10)
tmp         dw
bright      dw                  ; INIDISP の明るさ (NMIで反映)
.ENDE

.define JOY_UP    $0800
.define JOY_DOWN  $0400
.define JOY_LEFT  $0200
.define JOY_RIGHT $0100
.define JOY_RUN   $C000         ; B or Y

;--------------------------------------------------------------
; マクロ
;--------------------------------------------------------------
.MACRO DMA_VRAM ARGS src, dst, size
    lda #$80
    sta $2115
    ldx #dst
    stx $2116
    lda #$01
    sta $4300
    lda #$18
    sta $4301
    ldx #(src & $FFFF)
    stx $4302
    lda #:src
    sta $4304
    ldx #size
    stx $4305
    lda #$01
    sta $420B
.ENDM

.MACRO DMA_CGRAM ARGS src, dst, size
    lda #dst
    sta $2121
    lda #$00
    sta $4300
    lda #$22
    sta $4301
    ldx #(src & $FFFF)
    stx $4302
    lda #:src
    sta $4304
    ldx #size
    stx $4305
    lda #$01
    sta $420B
.ENDM

;==============================================================
; 起動
;==============================================================
.BANK 0 SLOT 0
.ORG $8000
.SECTION "Code" FORCE

Reset:
    sei
    clc
    xce
    jml Start               ; ROMミラー($00)から本来のバンク($C0)へ

EmptyHandler:
    rti

Start:
    rep #$38
    .ACCU 16
    .INDEX 16
    ldx #$1FFF
    txs
    lda #$0000
    tcd
    sep #$30
    .ACCU 8
    .INDEX 8
    lda #$00
    pha
    plb                     ; DB = 0 (レジスタ/低位RAMを素直に触れる)

    lda #$8F
    sta $2100               ; forced blank
    ldx #$33
@clr1:
    stz $2100,x
    dex
    bne @clr1
    ldx #$0D
@clr2:
    stz $4200,x
    dex
    bpl @clr2

    ; 低位RAMクリア
    rep #$30
    .ACCU 16
    .INDEX 16
    ldx #$0100
@clr3:
    stz $0000,x
    inx
    inx
    cpx #$1E00
    bne @clr3

    ; OAMシャドウ初期化 (全スプライトを画面外へ)
    ldx #$0000
    lda #$F000
@oam1:
    sta OAMBUF,x
    stz OAMBUF+2,x
    inx
    inx
    inx
    inx
    cpx #512
    bne @oam1
@oam2:
    stz OAMBUF,x
    inx
    inx
    cpx #544
    bne @oam2
    lda #$0002              ; 高位テーブル: スプライト0 = 大(16x16)
    sta OAMBUF+512

    ; ---- ビデオレジスタ ----
    sep #$20
    rep #$10
    .ACCU 8
    .INDEX 16
    lda #$01
    sta $2105               ; BGMODE 1
    lda #$03
    sta $2107               ; BG1 map @ $0000, 64x64
    lda #$02
    sta $210B               ; BG1 chr @ $2000
    lda #$03
    sta $2101               ; OBJ 8x8/16x16, chr @ $6000
    lda #$11
    sta $212C               ; BG1 + OBJ

    ; ---- グラフィック転送 (forced blank中) ----
    DMA_VRAM BgMap,    $0000, 8192
    DMA_VRAM BgTiles,  $2000, 288
    DMA_VRAM ObjTiles, $6000, 2560
    DMA_CGRAM BgPal,   0,   160
    DMA_CGRAM ObjPal,  128, 32

    ; ---- ゲーム状態 ----
    rep #$30
    .ACCU 16
    .INDEX 16
    lda #START_X
    sta px
    lda #START_Y
    sta py
    lda #$FFFF
    sta last_door
    stz bright
    jsr UpdateCamera
    jsr UpdateOAM

    sep #$20
    .ACCU 8
    lda #$81
    sta $4200               ; NMI + 自動パッド読み取り
    rep #$20
    .ACCU 16
    cli

    jsr FadeIn

MainLoop:
    jsr WaitFrame
    jsr UpdatePlayer
    jsr CheckDoor
    jsr UpdateCamera
    jsr UpdateOAM
    bra MainLoop

;==============================================================
; NMI : OAM転送 / スクロール / パッド読み取り / 明るさ反映
;==============================================================
NmiHandler:
    rep #$30
    pha
    phx
    phy
    phd
    phb
    sep #$20
    .ACCU 8
    lda #$00
    pha
    plb
    rep #$20
    .ACCU 16
    lda #$0000
    tcd
    sep #$20
    .ACCU 8

    lda $4210               ; NMIフラグ解除

    lda bright
    sta $2100

    ; OAM DMA
    ldx #$0000
    stx $2102
    lda #$00
    sta $4300
    lda #$04
    sta $4301
    ldx #OAMBUF
    stx $4302
    lda #$00
    sta $4304
    ldx #544
    stx $4305
    lda #$01
    sta $420B

    ; BG1 スクロール
    lda cam_x
    sta $210D
    lda cam_x+1
    sta $210D
    lda cam_y
    sta $210E
    lda cam_y+1
    sta $210E

    ; 自動パッド読み取り完了待ち
@pad:
    lda $4212
    and #$01
    bne @pad
    rep #$20
    .ACCU 16
    lda $4218
    sta joy
    sep #$20
    .ACCU 8
    lda #$01
    sta nmi_flag

    rep #$30
    .ACCU 16
    .INDEX 16
    plb
    pld
    ply
    plx
    pla
    rti

;==============================================================
; ユーティリティ (全て A16/XY16 で呼び出し・復帰)
;==============================================================
WaitFrame:
    sep #$20
    .ACCU 8
    stz nmi_flag
@w:
    lda nmi_flag
    beq @w
    rep #$20
    .ACCU 16
    rts

FadeIn:
    lda #0
@l:
    sta bright
    pha
    jsr WaitFrame
    jsr WaitFrame
    pla
    inc a
    cmp #16
    bne @l
    rts

FadeOut:
    lda #15
@l:
    sta bright
    pha
    jsr WaitFrame
    jsr WaitFrame
    pla
    dec a
    bpl @l
    rts

;--------------------------------------------------------------
; GetAttr : A=x(px), Y=y(px) -> A=属性値   (X破壊)
;--------------------------------------------------------------
GetAttr:
    lsr a
    lsr a
    lsr a
    sta tmp
    tya
    and #$FFF8
    asl a
    asl a
    asl a                   ; (y>>3)*64
    clc
    adc tmp
    tax
    lda.l AttrMap,x
    and #$00FF
    rts

;--------------------------------------------------------------
; CheckBlocked : (cx,cy)に足元ボックスを置いて壁に当たるか
;  -> carry=1 なら通行不可
;--------------------------------------------------------------
CheckBlocked:
    ldx #0
@loop:
    lda.l ProbeTbl,x
    and #$00FF
    clc
    adc cx
    sta tmp
    lda.l ProbeTbl,x
    xba
    and #$00FF
    clc
    adc cy
    tay
    lda tmp
    phx
    jsr GetAttr
    plx
    cmp #A_SOLID
    beq @blocked
    inx
    inx
    cpx #8
    bne @loop
    clc
    rts
@blocked:
    sec
    rts

.define A_SOLID $01

;--------------------------------------------------------------
; UpdatePlayer : 入力 -> 移動 -> アニメ
;--------------------------------------------------------------
UpdatePlayer:
    stz mdx
    stz mdy
    stz moving
    lda #1
    sta spd
    lda joy
    and #JOY_RUN
    beq @n0
    lda #2
    sta spd
@n0:
    lda joy
    and #JOY_UP
    beq @n1
    lda #$FFFF
    sta mdy
    lda #1
    sta face
@n1:
    lda joy
    and #JOY_DOWN
    beq @n2
    lda #1
    sta mdy
    stz face
@n2:
    lda joy
    and #JOY_LEFT
    beq @n3
    lda #$FFFF
    sta mdx
    lda #2
    sta face
@n3:
    lda joy
    and #JOY_RIGHT
    beq @n4
    lda #1
    sta mdx
    lda #3
    sta face
@n4:
    lda spd
    sta cnt
@step:
    ; --- X軸 ---
    lda mdx
    beq @skipx
    clc
    adc px
    sta cx
    lda py
    sta cy
    jsr CheckBlocked
    bcs @skipx
    lda cx
    sta px
    lda #1
    sta moving
@skipx:
    ; --- Y軸 ---
    lda mdy
    beq @skipy
    clc
    adc py
    sta cy
    lda px
    sta cx
    jsr CheckBlocked
    bcs @skipy
    lda cy
    sta py
    lda #1
    sta moving
@skipy:
    dec cnt
    bne @step

    ; --- 歩行アニメ ---
    lda moving
    beq @idle
    inc anim_cnt
    lda anim_cnt
    cmp #8
    bcc @done
    stz anim_cnt
    lda anim
    inc a
    and #$0003
    sta anim
    rts
@idle:
    stz anim
    stz anim_cnt
@done:
    rts

;--------------------------------------------------------------
; CheckDoor : 足元中心がドア属性なら EnterBuilding
;--------------------------------------------------------------
CheckDoor:
    lda py
    clc
    adc #13
    tay
    lda px
    clc
    adc #8
    jsr GetAttr
    cmp #$80
    bcc @no
    and #$007F
    jsr EnterBuilding
@no:
    rts

;--------------------------------------------------------------
; EnterBuilding : A = ドアID
;  ★ 後で屋内画面 / DL一覧 / ゲーム起動へ差し替えるフック
;--------------------------------------------------------------
EnterBuilding:
    sta last_door
    lda enter_cnt
    inc a
    cmp #10
    bcc @s
    lda #0
@s:
    sta enter_cnt
    jsr FadeOut

    ; --- ここに建物の中身を実装 (今は30フレーム待つだけ) ---
    ldx #30
@w:
    phx
    jsr WaitFrame
    plx
    dex
    bne @w

    ; ドアの1タイル下に出る
    lda last_door
    asl a
    tax
    lda.l DoorTbl,x
    and #$00FF
    asl a
    asl a
    asl a
    sta px
    lda.l DoorTbl,x
    xba
    and #$00FF
    asl a
    asl a
    asl a
    dec a
    sta py
    stz face
    stz anim
    jsr UpdateCamera
    jsr UpdateOAM
    jmp FadeIn

;--------------------------------------------------------------
; UpdateCamera : 主人公中心 / マップ端でクランプ (512x512)
;--------------------------------------------------------------
UpdateCamera:
    lda px
    sec
    sbc #120
    bpl @a
    lda #0
@a:
    cmp #257
    bcc @b
    lda #256
@b:
    sta cam_x
    lda py
    sec
    sbc #104
    bpl @c
    lda #0
@c:
    cmp #289
    bcc @d
    lda #288
@d:
    sta cam_y
    rts

;--------------------------------------------------------------
; UpdateOAM : OAMシャドウを更新（NMIで転送される）
;--------------------------------------------------------------
UpdateOAM:
    ; sprite 0 : 主人公
    lda px
    sec
    sbc cam_x
    and #$00FF
    sta tmp
    lda py
    sec
    sbc cam_y
    dec a                   ; OAMのYは1ライン下に表示される
    xba
    and #$FF00
    ora tmp
    sta OAMBUF

    lda face                ; フレーム = face*3 + AnimSeq[anim]
    asl a
    clc
    adc face
    sta tmp
    lda anim
    tax
    lda.l AnimSeq,x
    and #$00FF
    clc
    adc tmp
    tax
    lda.l FrameTile,x
    and #$00FF
    ora #$2000              ; priority 2, palette 0
    sta OAMBUF+2

    ; sprite 1 : 最後に入ったドアID (未入場は '-')
    lda #$0808
    sta OAMBUF+4
    lda last_door
    cmp #$FFFF
    bne @d1
    lda #10
@d1:
    clc
    adc #64
    ora #$2000
    sta OAMBUF+6

    ; sprite 2 : 入った回数
    lda #$0814
    sta OAMBUF+8
    lda enter_cnt
    clc
    adc #64
    ora #$2000
    sta OAMBUF+10
    rts

;==============================================================
; データ
;==============================================================
ProbeTbl:                   ; 足元ボックス (ox, oy) x4
    .db 3,10, 12,10, 3,15, 12,15
AnimSeq:
    .db 0,1,0,2

.ENDS

.SECTION "Data" FREE
FrameTile:  .incbin "build/assets/frame_tile.bin"
DoorTbl:    .incbin "build/assets/doors.bin"
BgTiles:    .incbin "build/assets/bg_tiles.bin"
BgPal:      .incbin "build/assets/bg_pal.bin"
ObjPal:     .incbin "build/assets/obj_pal.bin"
ObjTiles:   .incbin "build/assets/obj_tiles.bin"
AttrMap:    .incbin "build/assets/attr.bin"
BgMap:      .incbin "build/assets/bg_map.bin"
.ENDS

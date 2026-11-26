;***********************************************************************
;
;  CHESSMATE.ASM - Commodore Chessmate main ROM ($F000-$FFFF)
;
;  Microchess 1.5 by Peter Jennings, Commodore Chessmate 1978
;  (the same ROM is used in the Novag Chess Champion MK II)
;
;  ROM dumps: 4K 6332 ROM 005_2179 (= chessmate.bin)
;             early models 2x 2K: 901462-01 ($F000) + 901462-02 ($F800)
;  Opening book: 6530-024 RRIOT ROM, see OPENBOOK.ASM
;
;  Reconstructed source, Hans Otten, 2022, 2024, 2026
;  Information on the RRIOT timer and the opening book by Michael Gardi
;  Names of variables and routines follow the original Microchess
;  source (KIM-1, 1976) wherever the Chessmate code is the same.
;
;  Build: tasm -65 -b CHESSMATE.ASM CHESSMATE.BIN
;  The binary is identical to the 4K ROM image.
;
;***********************************************************************
;
;  HARDWARE
;
;  CPU   MOS 6504, 1 MHz, 13 address lines (A0-A12), so all addresses
;        repeat every 8K. The program uses $8B00 for the RRIOT and
;        $F000 for the ROM (the vectors are at $FFFA-$FFFF).
;  RAM   2x 2111 = 256 bytes at $0000, mirrored at $0100: zero page
;        and stack are the same memory!
;  RRIOT 6530-024: I/O ports, timer, 64 bytes RAM, 1K ROM (opening book)
;        $8B00 I/O and timer   $8B80 RAM   $8C00 ROM
;  ROM   6332 4K at $1000-$1FFF (seen as $F000-$FFFF)
;
;  Port A  PA0-PA6  LED segments a-g (output) / keyboard return lines
;                   (input, active low)
;          PA7      "Chessmate loses" LED (bit 7 of segment output)
;  Port B  PB0-PB2  to 74LS145 1-of-10 decoder:
;                   0-3 = display digit 1-4 (left to right)
;                   4,5 = keyboard row select
;                   6,7 = the piezo speaker sits between outputs 6 and
;                         7; toggling PB0 while 6/7 is selected makes
;                         the sound
;          PB3      "check" LED
;          PB4      colour LEDs (0: Chessmate plays black,
;                   1: Chessmate plays white)
;          PB5-PB7  not available on the 6530-024 (CS1, CS2, IRQ)
;  The RRIOT timer interrupt (IRQ) drives the chess clocks.
;  The NEW GAME key is wired to the RESET line.
;
;  KEYBOARD CODES (as returned by GETKEY)
;
;    1-8   keys A/1 - H/8     9  CLEAR     $0A  ENTER     0 = no key
;
;  COMMANDS (letter key followed by ENTER)
;
;    A   Chessmate plays black (you play white)
;    B   check / change the board (verify mode)
;    C   chess clock mode
;    D   show the chess clocks
;    E   stop the chess clocks
;    F   show level, F n ENTER sets level n (1-8)
;    G   Chessmate moves now
;    H   Chessmate plays white (you play black)
;    from-to ENTER   your move, e.g. E2E4
;    CLEAR           restart the input
;
;***********************************************************************
;
;  BOARD REPRESENTATION (as Microchess)
;
;  Each piece has a fixed entry in the table BOARD holding its square.
;  A square is $RF: R = rank 0-7, F = file 0-7. A square with bit 3 or
;  bit 7 set is off the board, $CC marks a captured piece.
;  The board is always stored from the point of view of the side to
;  move: rank 0 is its own back rank, and its pieces are in BOARD
;  ($00-$10), the pieces of the other side in BK ($11-$21). REVERSE
;  exchanges the two halves and mirrors all squares (EOR #$77).
;  Chessmate uses 17 pieces per side (Microchess 16): entry 1 is a
;  spare queen used for pawn promotion.
;
;  Index  0 K  1 Q (spare, for promotion)  2 Q  3,4 R  5,6 B  7,8 N
;         9-16 P       (opponent: index + $11)
;
;  SIDE ($56) converts between internal squares and the display:
;    display = nibble swap (internal EOR SIDE + $11)   (file, rank 1-8)
;  SIDE = $70 if Chessmate plays black, $07 if it plays white. Bit 6
;  of SIDE is set when Chessmate plays black (tested with BIT SIDE).
;
;***********************************************************************
;
;  RRIOT 6530-024
;
SAD     .EQU    $8B00        ;port A data: segments / key lines
PADD    .EQU    $8B01        ;port A data direction
SBD     .EQU    $8B02        ;port B data: decoder, LEDs
PBDD    .EQU    $8B03        ;port B data direction
CLK1T   .EQU    $8B04        ;write: timer /1, no IRQ
CLK8T   .EQU    $8B05        ;write: timer /8, no IRQ
CLK64T  .EQU    $8B06        ;write: timer /64, no IRQ
CLKKT   .EQU    $8B07        ;write: timer /1024, no IRQ
CLKRDI  .EQU    $8B07        ;read: bit 7 = timer has timed out
CLKRDT  .EQU    $8B06        ;read: timer value, disables the IRQ
CKINT   .EQU    $8B0E        ;read: timer value, IRQ enabled
                            ;(free running, used as random number)
CLKTI   .EQU    $8B0F        ;write: timer /1024 with IRQ
;
RSRAM   .EQU    $8B80        ;RRIOT RAM: game record, 32 bytes
BOOK    .EQU    $8C00        ;RRIOT ROM: opening book, 32x32 bytes
BOOKEND .EQU    $8FE0        ;start of the last opening
;
;***********************************************************************
;
;  ZERO PAGE  (shared with the stack, $0100-$01FF is the same RAM)
;
BOARD   .EQU    $00          ;$00-$10 squares of own pieces (side to move)
BOARDP  .EQU    $09          ;$09-$10 own pawns
BK      .EQU    $11          ;$11-$21 squares of the opponent's pieces
BKQ     .EQU    $13          ;opponent's queen
BKR1    .EQU    $14          ;opponent's rook 1
BKR2    .EQU    $15          ;opponent's rook 2
BKP     .EQU    $1A          ;$1A-$21 opponent's pawns
PIECE   .EQU    $22          ;current piece under analysis
SQUARE  .EQU    $23          ;to square or piece
STATE   .EQU    $24          ;state of analysis
VALUE   .EQU    $25          ;value of the move under analysis, high
VALUEL  .EQU    $26          ;value low byte (fine points)
BESTV   .EQU    $27          ;value of the best move found, high
BESTVL  .EQU    $28          ;value low / from square of the move made
BESTP   .EQU    $29          ;piece of the best move found
BESTM   .EQU    $2A          ;to square of the best move found
;
;  Count table, cleared by GNMZ/GNMX, indexed by STATE (as Microchess)
;
COUNT   .EQU    $2B          ;start of count table
BCAP2   .EQU    $2B          ;opponent capture 2      (STATE $FC)
WCAP2   .EQU    $2C          ;computer capture 2      (STATE $FD)
BCAP1   .EQU    $2D          ;opponent capture 1      (STATE $FE)
WCAP1   .EQU    $2E          ;computer capture 1      (STATE $FF)
BCAP0   .EQU    $2F          ;opponent capture 0      (STATE 0)
MOB     .EQU    $30          ;mobility                (+STATE)
MAXC    .EQU    $31          ;maximum capture         (+STATE)
CC      .EQU    $32          ;capture count           (+STATE)
DEF     .EQU    $33          ;own pieces defended     (+STATE)
BMOB    .EQU    $30          ;STATE 0: opponent's replies
BMAXC   .EQU    $31          ;
BCC     .EQU    $32          ;
XMAXC   .EQU    $35          ;STATE 4: the candidate move itself
WMOB    .EQU    $38          ;STATE 8: computer's continuation moves
WMAXC   .EQU    $39          ;
WCC     .EQU    $3A          ;
WDEF    .EQU    $3B          ;
PMOB    .EQU    $3C          ;STATE $C: position before the move
PCC     .EQU    $3E          ;
PDEF    .EQU    $3F          ;
RANDOM  .EQU    $38          ;random number for the opening book,
                            ;before the count table is used
;
WCAP0   .EQU    $40          ;computer capture 0 (value captured)
TSUM    .EQU    $45          ;exchange tree, running value  (,STATE)
TBEST   .EQU    $46          ;exchange tree, best value     (,STATE)
                            ;TBEST+0 = result of the exchange
INCHEK  .EQU    $47          ;square attacked flag, 0 = attacked
MOVEN   .EQU    $48          ;move table pointer (direction 1-16)
SP1     .EQU    $49          ;stack pointer for stack 1
MATEF   .EQU    $4A          ;mate search: this reply can be mated
REPLY   .EQU    $4B          ;mate search: opponent has a reply
MATE2   .EQU    $4C          ;mate search result, $FF = mate in 2
TGAIN   .EQU    $4F          ;exchange tree: gain on level $FE
TMAX    .EQU    $50          ;exchange tree: largest TGAIN
TFLAG   .EQU    $51          ;exchange tree flag / temporary sum
TLAST   .EQU    $52          ;exchange tree: last captured value
TSAFE   .EQU    $53          ;0 = no answer to a capture (mated)
TCNT    .EQU    $54          ;exchange tree: reply counter
SIDE    .EQU    $56          ;$70 Chessmate black, $07 white
LEGAL   .EQU    $57          ;player move found in the move list
CASTLE  .EQU    $59          ;$FF Chessmate may still castle
PCASTL  .EQU    $5A          ;not 0: the player has castled
LASTM1  .EQU    $5B          ;to square of last computer move
LASTM2  .EQU    $5C          ;to square of the move before
LASTP1  .EQU    $5D          ;piece of last computer move
LASTP2  .EQU    $5E          ;piece of the move before
EPSQ    .EQU    $5F          ;en passant square
MOVNUM  .EQU    $60          ;number of computer moves played
SP2     .EQU    $61          ;stack pointer for stack 2
TEMP2   .EQU    $68          ;temporary
TEMP    .EQU    $69          ;temporary
CSQ3    .EQU    $6A          ;$6A-$6F: rook can go quietly to
CSQ4    .EQU    $6B          ;square 3, 4, 5, 6, 2, 1 of the back
CSQ5    .EQU    $6C          ;rank, $FF = no. Used to decide on
CSQ6    .EQU    $6D          ;castling.
CSQ2    .EQU    $6E          ;
CSQ1    .EQU    $6F          ;
CAPT    .EQU    $70          ;index of the captured piece
PFROM   .EQU    $71          ;last player move, from square
PTO     .EQU    $72          ;last player move, to square
BOOKST  .EQU    $74          ;opening book: 0/1 active, $F0 off
RECPTR  .EQU    $75          ;pointer in game record RSRAM
BOOKPT  .EQU    $76          ;pointer to the opening (2 bytes)
LEDS    .EQU    $78          ;LED bits: 7 lose (PA7), 4 colour (PB4)
                            ;3 check (PB3), 0-2 always 0
CHECKV  .EQU    $79          ;WMAXC of the best move (=king: check)
CLKPRE  .EQU    $7A          ;$7A/$7B clock prescaler white/black
CLOCK   .EQU    $7C          ;$7C/$7D clock minutes white/black, BCD
CLKSEL  .EQU    $7E          ;running clock 0 = white, 1 = black
DMODE   .EQU    $7F          ;bit 7: display shows the clocks
OLDKY   .EQU    $80          ;key input temporary (debounce)
PROMP   .EQU    $81          ;opponent pawn that can promote, $FF none
PROMS   .EQU    $82          ;square where it promotes
DIS1    .EQU    $83          ;display digits 1,2 (left)
DIS2    .EQU    $84          ;display digits 3,4 (right)
CKLO    .EQU    $85          ;check test only if CKLO <= STATE
CKHI    .EQU    $86          ;and STATE < CKHI
DEPTH   .EQU    $87          ;exchange tree depth limit
XSRCH   .EQU    $88          ;0: also search quiet replies (level 8)
LEVEL   .EQU    $89          ;level 0-7 (displayed as 1-8)
TREAT   .EQU    $8A          ;negative: threat found in the tree
SNDCNT  .EQU    $8B          ;sound length counter
;
;  Second stack: Microchess uses two stacks. The normal stack starts at
;  $01FE (= $00FE) and grows down; the move stack (MOVE/UMOVE) starts at
;  $01B8 (= $00B8). Both live in the 256 bytes of RAM above $8B.
;
STACK2  .EQU    $B8
;
;***********************************************************************
;
        .ORG    $F000
;
;***********************************************************************
;
;  RESET - power on or NEW GAME key
;
;***********************************************************************
;
COLD    CLD                  ;binary mode
        CLI                  ;allow the clock interrupt
        LDX     #$FE         ;init stack
        TXS
;
        LDA     #$3F         ;PB0-PB5 outputs
        STA     PBDD         ;(PB5-PB7 do not exist on the 6530-024)
;
;  Test and clear the RAM: write $FF, compare, write $00, compare.
;  Hang with the faulty address in X if the RAM is bad.
;
        LDA     #$FF
        LDX     #$00
RAMTST  STA     BOARD,X
        CMP     BOARD,X
        BEQ     RAMOK
RAMERR  LDA     BOARD,X      ;RAM error: hang forever
        JMP     RAMERR
RAMOK   DEX
        BNE     RAMTST
        EOR     #$FF         ;$FF -> $00, second pass
        BEQ     RAMTST       ;all RAM is now 0
;
        LDA     #$05         ;exchange tree: piece is safe
        STA     TSAFE
;
;  Set up the board from SETW (computer white, as Microchess), then
;  reverse it: Chessmate starts as black.
;
        LDX     #$21         ;34 pieces
WHSET   LDA     SETW,X       ;from setw
        STA     BOARD,X      ;to board
        DEX
        BPL     WHSET
;
        STX     CASTLE       ;$FF: Chessmate may castle
        JSR     REVERSE      ;Chessmate plays black
        LDA     #$70
        STA     SIDE
;
;  Start sound: tones $20, $1C, ... $04 going up in pitch
;
        LDA     #$20
STSND   JSR     TONE2        ;two tones
        SEC
        SBC     #$04
        BNE     STSND
;
        LDX     #$04         ;level 4
        JMP     SETLV1       ;set level, display dashes
;
;***********************************************************************
;
;  MAIN COMMAND LOOP
;
;***********************************************************************
;
;  NEWCMD: display "----" and get a new command
;
NEWCMD  LDA     #$EE         ;four dashes
        STA     DIS1
        STA     DIS2
;
;  CHESS: get a new command, the display is not changed
;
CHESS   CLD                  ;initialize
        LDX     #$FE         ;two stacks
        TXS
        LDX     #STACK2
        STX     SP2
        LDA     LEDS         ;keep the lose and check LEDs
        AND     #$88
        BIT     SIDE         ;colour LED on if
        BVS     CHESS1       ;Chessmate plays white
        ORA     #$10
CHESS1  STA     LEDS
;
        LDX     #$00         ;digit counter
INLOOP  SEC                  ;(not used, GETKEY clears C)
        JSR     GETKEY       ;display moves, get key
        CMP     #$0A         ;[ENTER]
        BNE     INL1
        JMP     ENTER
INL1    CMP     #$09         ;[CLEAR]
        BEQ     NEWCMD       ;start again
        CPX     #$04         ;fifth digit:
        BMI     INL2
        LDX     #$00         ;start a new entry
INL2    CPX     #$00         ;first digit:
        BNE     INL3
        STX     DIS1         ;clear the display
        STX     DIS2
INL3    JSR     PUTDIG       ;put the key in the display
        JMP     INLOOP
;
;  PUTDIG: put key A in digit X (0-3) of DIS1/DIS2, X = X+1
;
PUTDIG  CPX     #$03
        BEQ     PUTD4
        CPX     #$02
        BEQ     PUTD3
        CPX     #$01
        BEQ     PUTD2
        ASL     A            ;digit 1: high nibble DIS1
        ASL     A
        ASL     A
        ASL     A
PUTD2   ORA     DIS1         ;digit 2: low nibble DIS1
        STA     DIS1
        INX
        RTS
;
PUTD3   ASL     A            ;digit 3: high nibble DIS2
        ASL     A
        ASL     A
        ASL     A
PUTD4   ORA     DIS2         ;digit 4: low nibble DIS2
        STA     DIS2
        INX
        RTS
;
;  CLKRST: clear both chess clocks and start the timer
;
CLKRST  LDA     #$00         ;clocks 00 00
        STA     CLOCK
        STA     CLOCK+1
        STA     CLKSEL       ;white's clock runs
;
        LDA     #$F5         ;first interrupt after 245*1024 us
        STA     CLKTI        ;start timer with interrupt
;
        LDA     #$F1         ;241 ticks to the first minute
        STA     CLKPRE
        STA     CLKPRE+1
        RTS
;
;***********************************************************************
;
;  [ENTER] pressed: X = number of digits entered
;
;***********************************************************************
;
ENTER   CPX     #$04         ;4 digits: a move
        BEQ     PMOVE
        CPX     #$00         ;nothing entered
        BNE     ENTER1
        JMP     NEWCMD
ENTER1  JMP     FUNC         ;1-3 digits: command
;
;-----------------------------------------------------------------------
;
;  PMOVE: the player's move, DIS1 = from, DIS2 = to (display form)
;
;-----------------------------------------------------------------------
;
PMOVE   LDA     MOVNUM       ;has Chessmate moved?
        BNE     PMOVE1
        BIT     SIDE         ;no: when Chessmate is white it
        BVC     PERR1        ;must move first (key G)
;
PMOVE1  LDA     DIS1         ;convert the move to squares as seen
        JSR     DTOSQ        ;by the player
        STA     DIS1
        LDA     DIS2
        JSR     DTOSQ
        STA     DIS2
;
;  Generate all legal moves of the player (STATE 3, with check test)
;  and count in LEGAL how often the move entered is found.
;
        LDA     #$00
        STA     LEGAL
        LDA     CKHI         ;check test for STATE 0-3
        PHA
        LDA     #$04
        STA     CKHI
        LDX     #$03         ;STATE = 3
        STX     STATE
        JSR     REVERSE      ;player's side
        JSR     GNM          ;generate, JANUS counts LEGAL
        JSR     REVERSE      ;Chessmate's side
        PLA
        STA     CKHI
;
        LDA     DIS2         ;convert the move to Chessmate's
        EOR     #$77         ;view of the board
        STA     DIS2
        STA     SQUARE
        STA     PTO          ;keep the player's move
        LDA     DIS1
        EOR     #$77
        STA     DIS1
        STA     PFROM
;
        LDX     #$11         ;which piece stands on the
PMSRCH  CMP     BK,X         ;from square? (X = $11 compares
                            ;PIECE, $22, as well)
        BEQ     PMFND
        DEX
        BPL     PMSRCH
PERR1   JMP     ERROR        ;no piece: error
;
PMFND   TXA                  ;piece found
        CLC
        ADC     #$11         ;index in BOARD
        STA     PIECE
        DEC     LEGAL        ;exactly one legal move found?
        BNE     PSPEC        ;no: special move?
        JSR     MOVE         ;yes: make it
;
;  Promotion: a player's pawn on Chessmate's back rank becomes the
;  first captured (free) piece from the spare queen ($12) on.
;
        LDX     PIECE
        CPX     #BKP         ;pawn?
        BMI     PMDONE
        LDA     SQUARE       ;to rank 0?
        AND     #$F0
        BNE     PMDONE
        LDA     #$CC         ;remove the pawn
        STA     BOARD,X
        LDX     #BK+1        ;find a free piece
PROM1   LDA     BOARD,X
        BMI     PROM2
        INX
        BNE     PROM1
PROM2   LDA     SQUARE       ;put it on the square
        STA     BOARD,X
;
PMDONE  LDA     LEDS         ;check and lose LEDs off
        AND     #$10
        STA     LEDS
TOGO    JMP     GO           ;Chessmate's move
;
;  PSPEC: move not in the list: castling or en passant?
;
PSPEC   LDX     PIECE
        CPX     #BK          ;king?
        BNE     PEPAS
        LDX     PCASTL       ;castling only once
        BNE     PERR2
        BIT     SIDE
        BVC     PCSTB        ;Chessmate white: player castles black
;
;  The player plays white (king on $74 in Chessmate's view). The rook
;  is moved here; the king is moved by MOVE.
;
        LDA     DIS1         ;king on e1?
        CMP     #$74
        BNE     PERR2
        LDA     DIS2
        CMP     #$76         ;king to g1: short castling
        BNE     PCSTW2
        JSR     MOVE
        LDA     #$75         ;rook h1 to f1
        STA     BKR1
        BNE     PCDONE
PCSTW2  CMP     #$72         ;king to c1: long castling
        BNE     PERR2
        JSR     MOVE
        LDA     #$73         ;rook a1 to d1
        STA     BKR2
        BNE     PCDONE
;
;  The player plays black (king on $73 in Chessmate's view)
;
PCSTB   LDA     DIS1         ;king on e8?
        CMP     #$73
        BNE     PERR2
        LDA     DIS2
        CMP     #$71         ;king to g8: short castling
        BNE     PCSTB2
        JSR     MOVE
        LDA     #$72         ;rook h8 to f8
        STA     BKR1
        BNE     PCDONE
PCSTB2  CMP     #$75         ;king to c8: long castling
        BNE     PERR2
        JSR     MOVE
        LDA     #$74         ;rook a8 to d8
        STA     BKR2
PCDONE  STA     PCASTL       ;player has castled
        BNE     TOGO
;
;  PEPAS: en passant. A player's pawn on Chessmate's rank 3 moves to
;  EPSQ, the square the last Chessmate pawn passed with a double step.
;
PEPAS   CPX     #BKP         ;pawn?
        BMI     PERR2
        LDA     EPSQ         ;to the en passant square?
        CMP     DIS2
        BNE     PERR2
        CLC                  ;square of the pawn passed
        ADC     #$10
        STA     SQUARE
        LDA     BOARD,X      ;player's pawn on rank 3?
        AND     #$F0
        CMP     #$30
        BNE     PERR2
        JSR     MOVE         ;capture the pawn
        LDA     DIS2
        STA     SQUARE
        JSR     MOVE         ;and move to the e.p. square
        JMP     GO
;
PERR2   JMP     ERROR
;
;-----------------------------------------------------------------------
;
;  FUNC: command key + [ENTER], DIS1 high nibble = command key
;
;-----------------------------------------------------------------------
;
FUNC    LDA     DIS1
        AND     #$F0
        CMP     #$10         ;[A] Chessmate plays black
        BNE     FUNCH
        BIT     SIDE         ;already black?
        BVS     FUNCX
        JSR     REVERSE      ;change sides
        LDA     #$70
        LDX     #$00         ;white's clock
SETSID  STA     SIDE
        STX     CLKSEL
FUNCX   JMP     NEWCMD
;
FUNCH   CMP     #$80         ;[H] Chessmate plays white
        BNE     FUNCG
        BIT     SIDE         ;already white?
        BVC     FUNCX
        JSR     REVERSE      ;change sides
        LDA     #$07
        LDX     #$01         ;black's clock
        BNE     SETSID
;
FUNCG   CMP     #$70         ;[G] Chessmate moves now
        BNE     FUNCB
        JMP     GO
;
;  [B] verify / change the board. Shows all pieces, player's pieces
;  first (pawns ... king), then Chessmate's. ENTER = next piece,
;  two digits = new square, CLEAR = remove the piece.
;
FUNCB   CMP     #$20         ;[B]
        BNE     FUNCF
        LDX     #$02         ;digits 3,4 can be entered
        LDY     #$21         ;last piece
VERNXT  LDA     PSYM,Y       ;piece symbol
        STA     DIS1
        LDA     BOARD,Y      ;square
        BMI     VERCAP       ;captured: blank
        JSR     SQTOD        ;to display form
VERSQ   STA     DIS2
VERKEY  JSR     GETKEY       ;display moves, get key
        CMP     #$0A         ;[ENTER]
        BNE     VERDIG
        LDX     #$F0         ;board changed: opening book off
        STX     BOOKST
        LDX     #$02         ;and no castling for Chessmate
        STX     CASTLE
        LDA     DIS2         ;no square: captured
        BEQ     VERREM
        JSR     DTOSQ        ;to square
        EOR     #$77
VERPUT  STA     BOARD,Y      ;(CLEAR gives a square with bit 7 set,
        DEY                  ;which is a captured piece)
        BPL     VERNXT       ;next piece
        JMP     NEWCMD       ;all done: "----"
;
VERCAP  LDA     #$00         ;blank digits 3,4
        BEQ     VERSQ
VERREM  LDA     #$CC         ;captured
        BNE     VERPUT
;
VERDIG  CPX     #$02         ;first digit of a new square:
        BNE     VERD1
        PHA                  ;clear digits 3,4
        LDA     #$00
        STA     DIS2
        PLA
VERD1   JSR     PUTDIG       ;put the digit in the display
        CPX     #$04         ;both digits: start again
        BMI     VERKEY
        LDX     #$02
        BNE     VERKEY
;
;  [F] level: F ENTER shows the level, F n ENTER sets level n
;
FUNCF   CMP     #$60         ;[F]
        BNE     FUNCE
        CPX     #$02         ;F n?
        BEQ     SETLV
        LDX     LEVEL        ;show level "F  n"
        INX
        STX     DIS2
        JMP     CHESS
;
SETLV   LDA     DIS1         ;level 1-8
        AND     #$0F
        TAX
SETLV1  DEX                  ;level 0-7
        BPL     SETLV2
        JMP     ERROR
SETLV2  LDA     LVCKLO,X     ;get the level parameters
        STX     LEVEL
        STA     CKLO
        LDA     LVCKHI,X
        STA     CKHI
        LDA     LVDEPT,X
        STA     DEPTH
        LDA     LVXSRC,X
        STA     XSRCH
FUNCX2  JMP     NEWCMD
;
FUNCE   CMP     #$50         ;[E] stop the clocks
        BNE     FUNCD
        JSR     CLKSTP
FUNCX3  JMP     NEWCMD
;
FUNCD   CMP     #$40         ;[D] show the clocks
        BNE     FUNCC
        JSR     GETKYC       ;until a key is pressed
        BNE     FUNCX3
;
;  [C] chess clock mode. H starts white's clock, A starts black's
;  clock, E stops the clocks, any other key leaves the mode.
;
FUNCC   CMP     #$30         ;[C]
        BNE     FUNCER
        JSR     CLKRST       ;clocks to 00 00
        BNE     CLKMD4       ;(JMP) clocks stopped
CLKMD   JSR     GETKYC       ;show clocks, get key
CLKMD1  CMP     #$08         ;[H]: white's clock
        BNE     CLKMD2
        LDA     #$10
        STA     LEDS
        LDA     #$00
        STA     CLKSEL
        BEQ     CLKMD
CLKMD2  CMP     #$01         ;[A]: black's clock
        BNE     CLKMD3
        LDA     #$01
        STA     CLKSEL
        LDA     #$00
        STA     LEDS
        BEQ     CLKMD
CLKMD3  CMP     #$05         ;[E]: stop
        BNE     FUNCX2       ;other key: leave
CLKMD4  JSR     CLKSTP
        JMP     CLKMD1
;
;  CLKSTP: stop the clocks until a key is pressed. Reading the timer at
;  CLKRDT disables the timer interrupt; writing the value back to CLKTI
;  restarts it.
;
CLKSTP  LDX     CLKRDT       ;read timer, IRQ off
        JSR     GETKYC       ;show clocks, wait for a key
        STX     CLKTI        ;restart timer with IRQ
        RTS
;
FUNCER  JMP     ERROR
;
;  DTOSQ: display form (file, rank) to square, seen by the player.
;  The result EOR #$77 is the square seen by Chessmate.
;
DTOSQ   SEC
        SBC     #$11
        EOR     SIDE
        JMP     SWAPN
;
;  ERROR: show " ? ?", buzz, and get a new move
;
ERROR   LDA     #$0A         ;"?"
        STA     DIS1
        STA     DIS2
        DEC     SNDCNT       ;$FF: 8 times
ERR1    JSR     TONE8        ;tone
        JSR     DLY64        ;and show the display
        LSR     SNDCNT
        BNE     ERR1
        LDX     #$00
        JMP     INLOOP
;
;***********************************************************************
;
;  REVERSE: exchange sides. The pieces of both sides change places in
;  the table and all squares are mirrored (EOR #$77).
;
;***********************************************************************
;
REVERSE LDX     #$10         ;17 pieces
ETC     LDY     BK,X         ;exchange
        LDA     BOARD,X      ;and mirror
        EOR     #$77
        STA     BK,X
        TYA
        EOR     #$77
        STA     BOARD,X
        DEX
        BPL     ETC
        RTS
;
;***********************************************************************
;
;  BKMOVE: play the move from the opening book at (BOOKPT),Y
;
;***********************************************************************
;
BKMOVE  LDA     (BOOKPT),Y   ;from square
        PHA
        INY
        LDA     (BOOKPT),Y   ;to square
        STA     BESTM
        PLA
        LDX     #$11         ;find the piece
BKM1    CMP     BOARD,X
        BEQ     BKM2
        DEX
        BPL     BKM1
        JMP     BKOFF        ;not there: book off, think
;
BKM2    STX     BESTP        ;piece found
        CPX     #$00         ;king: castling?
        BNE     BKM6
;
;  The book castles: move the rook here, the king later
;
        LDA     BESTM
        LDX     #$03         ;rook 1
        CMP     #$06         ;black O-O: e8-g8
        BNE     BKM3
        LDA     #$05         ;rook h8 to f8
        STA     BOARD,X
        BNE     BKM6
BKM3    CMP     #$01         ;white O-O: e1-g1
        BNE     BKM4
        LDA     #$02         ;rook h1 to f1
        STA     BOARD,X
        BNE     BKM6
BKM4    INX                  ;rook 2
        CMP     #$02         ;black O-O-O: e8-c8
        BNE     BKM5
        LDA     #$03         ;rook a8 to d8
        STA     BOARD,X
        BNE     BKM6
BKM5    CMP     #$05         ;white O-O-O: e1-c1
        BNE     BKM6
        LDA     #$04         ;rook a1 to d1
        STA     BOARD,X
BKM6    JMP     MAKEMV       ;make the move
;
;***********************************************************************
;
;  IRQ: RRIOT timer interrupt, every 244*1024 us = 1/4 second.
;  Every 240 interrupts one minute is added to the running clock.
;  The clocks count minutes 00-59 in BCD.
;
;***********************************************************************
;
IRQ     PHA                  ;save registers
        TXA
        PHA
        TYA
        PHA
        LDA     #$5D         ;short wait (93 us), this also
        STA     CLK1T        ;clears the timer interrupt
IRQ1    BIT     CLKRDI       ;timed out?
        BPL     IRQ1
        LDX     CLKSEL       ;running clock
        DEC     CLKPRE,X     ;1/4 seconds
        BNE     IRQ3
        LDA     #$F0         ;240 = 1 minute
        STA     CLKPRE,X
        SED                  ;add one minute
        CLC
        LDA     CLOCK,X
        ADC     #$01
        CMP     #$60         ;60 minutes:
        BNE     IRQ2
        LDA     #$00         ;back to 00
IRQ2    STA     CLOCK,X
IRQ3    LDA     #$F4         ;restart the timer with IRQ
        STA     CLKTI
        PLA                  ;restore registers
        TAY
        PLA
        TAX
        PLA
        RTI
;
;***********************************************************************
;
;  GO: Chessmate's move. Play from the opening book or think.
;
;***********************************************************************
;
GOERR   JMP     ERROR
;
GO      LDA     BOARD        ;a king is captured:
        BMI     GOERR        ;game over
        LDA     BK
        BMI     GOERR
        LDA     #$00         ;no en passant
        STA     EPSQ
        LDA     CKINT        ;random number
        STA     RANDOM
        LDA     #$00         ;Chessmate's clock runs:
        BIT     SIDE         ;0 = white
        BVC     GO1
        LDA     #$01         ;1 = black
GO1     STA     CLKSEL
;
;  Did the player's last move have a pawn double step? Then the
;  square passed is the en passant square for Chessmate.
;
        LDA     PIECE
        CMP     #BKP         ;pawn?
        BMI     GO2
        LDA     PFROM
        SEC
        SBC     PTO
        CMP     #$20         ;two ranks?
        BNE     GO2
        LDA     PTO          ;square passed
        CLC
        ADC     #$10
        STA     EPSQ
;
;  Add the player's move to the game record (not at the start of the
;  game when Chessmate plays white).
;
GO2     LDY     RECPTR       ;first move of the game?
        BNE     GO3
        LDA     BOOKST       ;book active:
        BMI     GO2A
        JSR     CLKRST       ;start the clocks
GO2A    BIT     SIDE         ;Chessmate white: no player
        BVC     GO4          ;move to record
        LDA     PFROM        ;Chessmate black and no player
        ORA     PTO          ;move: error
        BEQ     GOERR
GO3     LDA     PFROM        ;record the player's move as seen
        EOR     #$77         ;by the player
        JSR     RECORD
        LDA     PTO
        EOR     #$77
        JSR     RECORD
;
;  Opening book. Start with a random opening, look for an opening
;  that matches the game record, try all openings from there to the
;  end and once more from the start, then switch the book off.
;
GO4     LDA     BOOKST       ;book off?
        BMI     THINK
        LDA     #$00         ;first search
        STA     BOOKST
        LDA     RANDOM       ;random opening 0-31:
        AND     #$03         ;bits 0,1 = address bits 8,9
        ORA     #BOOK/256
        STA     BOOKPT+1
        LDA     RANDOM       ;bits 2-4 = address bits 5-7
        AND     #$1C
        ASL     A
        ASL     A
        ASL     A
        STA     BOOKPT
;
BKSRCH  LDY     #$00         ;compare the game record
        CPY     RECPTR       ;with this opening
        BEQ     BKFND
BKCMP   LDA     RSRAM,Y
        CMP     (BOOKPT),Y
        BNE     BKNXT
        INY
        CPY     RECPTR
        BNE     BKCMP
BKFND   JMP     BKMOVE       ;same: play the next book move
;
BKNXT   LDA     BOOKPT       ;next opening
        CLC
        ADC     #$20
        STA     BOOKPT
        LDA     BOOKPT+1
        ADC     #$00
        STA     BOOKPT+1
        LDA     BOOKPT       ;past the last one?
        CMP     #(BOOKEND+1)&$FF
        LDA     BOOKPT+1
        SBC     #BOOKEND/256
        BCC     BKSRCH
        LDA     BOOKST       ;second search done:
        BNE     BKOFF
        INC     BOOKST       ;second search from the start
        LDA     #BOOK/256
        STA     BOOKPT+1
        LDA     #BOOK&$FF
        STA     BOOKPT
        JMP     BKSRCH
;
BKOFF   LDA     #$F0         ;switch the book off
        STA     BOOKST
;
;-----------------------------------------------------------------------
;
;  THINK: find the best move (as Microchess GO/NOOPEN)
;
;-----------------------------------------------------------------------
;
THINK   LDX     #$0C         ;STATE = $C
        STX     STATE
        STX     BESTVL       ;clear best value
        STX     BESTV
        LDX     #$14         ;generate the moves of the
        JSR     GNMX         ;position now (counts P...)
;
        LDX     #$04         ;STATE = 4
        STX     STATE
        LDA     #$FF
        LDX     #$05         ;no castling squares known
CSQCLR  STA     CSQ3,X
        DEX
        BPL     CSQCLR
        STA     PROMP        ;no promotion threat
        JSR     GNMZ         ;generate and test all moves
;
;  The best move is found (also entered from PUSH with a mate)
;
BESTMV  LDA     LEDS         ;check LED on if the best
        AND     #$F7         ;move gives check
        LDX     CHECKV
        CPX     POINTS
        BEQ     BMV1
        BNE     BMV2
BMV1    ORA     #$08
BMV2    STA     LEDS
        LDX     BESTV        ;get best move
        CPX     #$0F         ;if none
        BCS     BMV4
;
;  No move: checkmate or stalemate
;
        LDA     #$00         ;is the king attacked?
        JSR     ATTACK
        LDA     INCHEK
        BMI     BMV3         ;no: stalemate
        LDA     LEDS         ;yes: Chessmate is mate,
        ORA     #$80         ;"Chessmate loses" LED on
        STA     LEDS
MATSND  LDA     SNDCNT       ;sound
        JSR     TONE
        DEC     SNDCNT
        BNE     MATSND
BMV3    LDA     #$00         ;show the king's square
        STA     BESTP        ;(king to its own square)
        LDA     BOARD
        STA     BESTM
        JMP     MAKEMV
;
;  Castling. Chessmate castles when the best move is a quiet move
;  (value $80 or $81), it may still castle, and the rooks could go
;  to the squares between king and rook (CSQ1-6, set by STRATGY).
;
BMV4    LDA     LEDS         ;lose LED off
        AND     #$7F
        STA     LEDS
        LDA     BESTV
        CMP     #$82         ;value $82 or more:
        BPL     BMV5         ;no castling
        CMP     #$80
        BMI     MAKEMV
        LDA     CASTLE       ;king or board changed?
BMV5    BPL     MAKEMV
        LDA     CSQ1         ;squares 1 and 2 free?
        BMI     CST3
        LDA     CSQ2
        BMI     CST3
        LDA     BOARD        ;king on 3 (Chessmate white)?
        CMP     #$03
        BEQ     CST1
        LDA     CSQ3         ;black O-O-O, square 3 free?
        BMI     CST3
        STA     SQUARE       ;rook 2 to square 3 (d8)
        LDA     #$04
        STA     PIECE
        JSR     MOVE
        LDA     #$00         ;king to square 2 (c8)
        STA     BESTP
        LDA     #$02
        STA     BESTM
        BNE     CSTX
;
CST1    LDA     #$03         ;white O-O
        STA     PIECE        ;rook 1 to square 2 (f1)
        LDA     #$02
        STA     SQUARE
        JSR     MOVE
        LDA     #$00         ;king to square 1 (g1)
        STA     BESTP
        LDA     #$01
        STA     BESTM
        BNE     CSTX
;
CST3    LDA     CSQ6         ;squares 5 and 6 free?
        BMI     MAKEMV
        LDA     CSQ5
        BMI     MAKEMV
        LDA     BOARD        ;king on 4 (Chessmate black)?
        CMP     #$04
        BEQ     CST4
        LDA     CSQ4         ;white O-O-O, square 4 free?
        BMI     MAKEMV
        STA     SQUARE       ;rook 2 to square 4 (d1)
        LDA     #$04
        STA     PIECE
        JSR     MOVE
        LDA     #$00         ;king to square 5 (c1)
        STA     BESTP
        LDA     #$05
        STA     BESTM
        BNE     CSTX
;
CST4    LDA     #$05         ;black O-O
        STA     SQUARE       ;rook 1 to square 5 (f8)
        LDA     #$03
        STA     PIECE
        JSR     MOVE
        LDA     #$00         ;king to square 6 (g8)
        STA     BESTP
        LDA     #$06
        STA     BESTM
CSTX    LDA     LEDS         ;check LED off
        AND     #$F7
        STA     LEDS
;
;-----------------------------------------------------------------------
;
;  MAKEMV: make the move BESTP to BESTM (as Microchess MV2)
;
;-----------------------------------------------------------------------
;
MAKEMV  LDX     BESTP        ;king moves:
        BNE     MKM1         ;no castling any more
        STX     CASTLE
MKM1    LDA     BOARD,X      ;from square
        STA     BESTVL
        STX     PIECE
        LDA     BESTM
        STA     SQUARE
        CPX     #$09         ;pawn?
        BMI     MKM3
        CMP     EPSQ         ;en passant:
        BNE     MKM2
        PHA                  ;first capture the pawn
        SEC                  ;behind the e.p. square
        SBC     #$10
        STA     SQUARE
        JSR     MOVE
        PLA
        STA     SQUARE
MKM2    LDA     #$AC         ;no en passant square for
        STA     EPSQ         ;the player
        LDA     SQUARE       ;double step?
        SEC
        SBC     BOARD,X
        CMP     #$20
        BNE     MKM3
        LDA     SQUARE       ;the square passed is the
        SEC                  ;en passant square for the player
        SBC     #$10
        STA     EPSQ
MKM3    JSR     MOVE         ;make the move
        LDA     LASTP1       ;remember the last two moves
        STA     LASTP2       ;(to avoid moving back and forth)
        LDA     BESTP
        STA     LASTP1
        LDA     LASTM1
        STA     LASTM2
        LDA     BESTM
        STA     LASTM1
        INC     MOVNUM
;
;  Promotion: a pawn on rank 7 becomes the first captured piece from
;  the king on, normally the spare queen.
;
        LDX     BESTP
        CPX     #$09         ;pawn?
        BMI     SHOWMV
        LDA     BESTM        ;to rank 7?
        AND     #$70
        CMP     #$70
        BNE     SHOWMV
        LDA     #$CC         ;remove the pawn
        STA     BOARD,X
        LDX     #$00         ;find a free piece
MKPRM1  LDA     BOARD,X
        BMI     MKPRM2
        INX
        BNE     MKPRM1
MKPRM2  LDA     BESTM        ;put it on the square
        STA     BOARD,X
;
;  Show the move, play it as sounds and record it
;
SHOWMV  LDA     #$00
        STA     DIS2
        LDA     BESTVL       ;from square
        JSR     RECORD
        JSR     SQTOD
        STA     DIS1
        JSR     PLAYBT       ;sound
        LDA     BESTM        ;to square
        JSR     RECORD
        JSR     SQTOD
        STA     DIS2
        JSR     PLAYBT       ;sound
        LDA     #$00         ;start the player's clock
        BIT     SIDE
        BVS     SHMV1
        LDA     #$01
SHMV1   STA     CLKSEL
;
;  Check: beep, then see if the player has any legal move left
;
        LDA     LEDS         ;check?
        AND     #$08
        BEQ     SHMVX
        DEC     SNDCNT       ;yes: beep beep
SHMV2   JSR     BEEP
        LSR     SNDCNT
        BNE     SHMV2
        LDA     CKHI         ;count the player's legal replies
        PHA                  ;in PMOB (STATE $C, check test on)
        STA     PMOB
        LDX     #$0C
        STX     STATE
        INX
        STX     CKHI
        JSR     GENRM
        PLA
        STA     CKHI
        CMP     PMOB         ;no legal reply:
        BNE     SHMVX
        LDX     #$20         ;checkmate, play a tune
MATE1   TXA
        JSR     TUNE
        DEX
        BNE     MATE1
SHMVX   JMP     CHESS        ;wait for the player
;
;  SQTOD: square to display form (file, rank 1-8)
;
SQTOD   EOR     SIDE         ;as the player sees it
        CLC
        ADC     #$11         ;1-8
;
;  SWAPN: exchange the nibbles of A
;
SWAPN   PHA
        LSR     A
        LSR     A
        LSR     A
        LSR     A
        STA     TEMP
        PLA
        ASL     A
        ASL     A
        ASL     A
        ASL     A
        ORA     TEMP
        RTS
;
;  RECORD: add square A to the game record in RRIOT RAM. After 32
;  bytes (16 half moves) the book is switched off and the record
;  wraps around (it is then used to find repeated moves).
;
RECORD  LDY     RECPTR
        STA     RSRAM,Y
        INY
        CPY     #$20         ;full?
        BMI     REC1
        LDY     #$F0         ;book off
        STY     BOOKST
        LDY     #$00         ;wrap
REC1    STY     RECPTR
        RTS
;
;***********************************************************************
;
;  ATTACK: is the square of piece A (side to move) attacked by the
;  other side? Result in INCHEK: 0 = attacked, negative = safe.
;  (new in Chessmate, much faster than the Microchess CHKCHK that
;  generates all replies)
;
;  Look from the square in all 16 directions one step (STATE $F8:
;  king, pawn and knight attacks) and along the 8 lines (STATE $F9:
;  queen, rook and bishop). JANUS calls ATTCHK for every capture.
;
;***********************************************************************
;
ATTACK  STA     PIECE
        JSR     RESET        ;square of the piece
        LDA     #$F8         ;STATE $F8
        STA     STATE
        STA     INCHEK       ;not attacked
        LDX     #$10         ;16 directions
        STX     MOVEN
ATT1    JSR     SNGMV        ;one step
        BNE     ATT1
        LDA     INCHEK       ;attacked?
        BPL     ATT3
        LDA     #$F9         ;STATE $F9
        STA     STATE
        LDA     #$08         ;8 lines
        STA     MOVEN
ATT2    JSR     LINE
        BNE     ATT2
ATT3    RTS
;
;  ATTCHK: a piece CAPT was found, does it attack in direction MOVEN?
;
ATTCHK  CPX     #$F9         ;lines?
        BEQ     ATTLIN
        LDX     CAPT         ;single steps:
        LDA     MOVEN
        CMP     #$09         ;knight directions 9-16
        BPL     ATTKN
        CPX     #BK          ;king attacks
        BEQ     ATTYES
        CPX     #BKP         ;pawn?
        BMI     ATTNO
        CMP     #$06         ;pawns attack diagonally
        BEQ     ATTYES       ;(directions 5 and 6)
        CMP     #$05
        BEQ     ATTYES
ATTNO   RTS
;
ATTKN   CPX     #BK+7        ;knights attack
        BEQ     ATTYES
        CPX     #BK+8
        BNE     ATTNO2
ATTYES  LDA     #$00         ;attacked!
        STA     INCHEK
        RTS
;
ATTLIN  LDA     MOVEN        ;lines:
        LDX     CAPT
        CPX     #BK+1        ;queens attack on all lines
        BEQ     ATTYES
        CPX     #BK+2
        BEQ     ATTYES
        CMP     #$05         ;diagonals 5-8?
        BPL     ATTBI
        CPX     #BK+3        ;rooks attack on lines 1-4
        BEQ     ATTYES
        CPX     #BK+4
        BEQ     ATTYES
ATTNO2  RTS
;
ATTBI   CPX     #BK+5        ;bishops attack on diagonals
        BEQ     ATTYES
        CPX     #BK+6
        BEQ     ATTYES
        RTS
;
;***********************************************************************
;
;  GENERATE ALL MOVES FOR ONE SIDE, CALL JANUS AFTER EACH ONE FOR
;  THE NEXT STEP (as Microchess, 17 pieces)
;
;***********************************************************************
;
GNMZ    LDX     #$10         ;clear
GNMX    LDA     #$00         ;counters
CLEAR   STA     COUNT,X
        DEX
        BPL     CLEAR
;
GNM     LDA     #$11         ;set up
        STA     PIECE        ;piece
NEWP    DEC     PIECE        ;new piece
        BPL     NEX          ;all done?
        RTS                  ;-yes
;
NEX     JSR     RESET        ;ready
        LDY     PIECE        ;get piece
        LDX     #$08
        STX     MOVEN        ;common start
        CPY     #$09         ;what is it?
        BPL     PAWN         ;pawn
        CPY     #$07
        BPL     KNIGHT       ;knight
        CPY     #$05
        BPL     BISHOP       ;bishop
        CPY     #$02
        BEQ     QUEEN        ;queen
        BPL     ROOK         ;rook
        CPY     #$01
        BEQ     QUEEN        ;spare queen
;
KING    JSR     SNGMV        ;must be king!
        BNE     KING         ;moves
        BEQ     NEWP         ;8 to 1
QUEEN   JSR     LINE
        BNE     QUEEN        ;moves
        BEQ     NEWP         ;8 to 1
;
ROOK    LDX     #$04
        STX     MOVEN        ;moves
AGNR    JSR     LINE         ;4 to 1
        BNE     AGNR
        BEQ     NEWP
;
BISHOP  JSR     LINE
        LDA     MOVEN        ;moves
        CMP     #$04         ;8 to 5
        BNE     BISHOP
        BEQ     NEWP
;
KNIGHT  LDX     #$10
        STX     MOVEN        ;moves
AGNN    JSR     SNGMV        ;16 to 9
        LDA     MOVEN
        CMP     #$08
        BNE     AGNN
        BEQ     NEWP
;
PAWN    JSR     PAWNMV
        JMP     NEWP
;
;  PAWNMV: pawn moves, captures and en passant
;
PAWNMV  LDX     #$06
        STX     MOVEN
P1      JSR     CMOVE        ;right cap?
        BMI     P2           ;illegal
        BVS     P1A          ;capture: yes
        LDX     STATE        ;no capture: en passant?
        CPX     #$04         ;(only for Chessmate's own
        BNE     P2           ;moves, STATE 4)
        LDA     SQUARE
        CMP     EPSQ
        BNE     P2
P1A     PHP
        JSR     JANUS        ;yes
        PLP
P2      JSR     RESET
        DEC     MOVEN        ;left cap?
        LDA     MOVEN
        CMP     #$05
        BEQ     P1
P3      JSR     CMOVE        ;ahead
        BVS     P4           ;illegal
        BCS     P3A          ;in check: no move, but
        BMI     P4           ;try the double step
        PHP
        JSR     JANUS
        PLP
P3A     LDA     SQUARE       ;gets to
        AND     #$F0         ;3rd rank?
        CMP     #$20
        BEQ     P3           ;do double
P4      RTS
;
;  SNGMV: calculate single step moves for K,N
;
SNGMV   JSR     CMOVE        ;calc move
        BMI     ILL1         ;-if legal
        PHP
        JSR     JANUS        ;-evaluate
        PLP
ILL1    JSR     RESET
        DEC     MOVEN
        RTS
;
;  LINE: calculate all moves down a straight line for Q,B,R
;
LINE    JSR     CMOVE        ;calc move
        BCC     OVL          ;no chk
        BVC     LINE         ;nocap
OVL     BMI     ILL          ;return
        PHP
        JSR     JANUS        ;evaluate posn
        PLP
        BVC     LINE         ;not a cap
ILL     JSR     RESET        ;line stopped
        DEC     MOVEN        ;next dir
        RTS
;
;***********************************************************************
;
;  CMOVE calculates the to square using SQUARE and the move table,
;  flags set as follows:
;    N - illegal move
;    V - capture (legal unless in check)
;    C - illegal because of check
;  [my thanks to Jim Butterfield who wrote this more efficient
;   version of CMOVE]
;  Chessmate: the check test uses ATTACK and is only done when
;  CKLO <= STATE < CKHI (depends on the level).
;
;***********************************************************************
;
CMOVE   LDA     SQUARE       ;get square
        LDX     MOVEN        ;move pointer
        CLC
        ADC     MOVEX,X      ;move list
        STA     SQUARE       ;new pos'n
        AND     #$88
        BNE     ILLEGAL      ;off board
        LDA     SQUARE
;
        LDX     #$22
LOOP    DEX                  ;is to
        BMI     NO           ;square
        CMP     BOARD,X      ;occupied?
        BNE     LOOP
;
        CPX     #BK          ;by self?
        BMI     OWNPC
;
        STX     CAPT         ;captured piece
        LDA     #$7F         ;must be cap!
        ADC     #$01         ;set V flag
        BVS     SPX          ;(JMP)
;
NO      CLV                  ;no capture
;
SPX     LDA     STATE        ;should we
        CMP     CKLO         ;do the
        BMI     RETL         ;check check?
        CMP     CKHI
        BPL     RETL
;
;  CHKCHK: make the move and see if the own king is attacked
;
CHKCHK  PHA                  ;state
        PHP
        LDA     CAPT
        PHA
        JSR     MOVE         ;make the move
        LDA     #$00         ;is the king attacked?
        JSR     ATTACK
        JSR     UMOVE        ;unmake the move
        PLA
        STA     CAPT
        PLP
        PLA
        STA     STATE
        LDA     INCHEK
        BMI     RETL         ;no - safe
        SEC                  ;yes - in chk
        LDA     #$FF
        RTS
;
RETL    CLC                  ;legal
        LDA     #$00         ;return
        RTS
;
;  Own piece on the to square: count it as defended (STATE 4, 8, $C)
;
OWNPC   TXA
        LDX     STATE
        CPX     #$04
        BMI     ILLEGAL
        INC     DEF,X
;
ILLEGAL LDA     #$FF
        CLC                  ;illegal
        CLV                  ;return
        RTS
;
;  RESET: replace piece on correct square
;
RESET   LDX     PIECE        ;get logat
        LDA     BOARD,X      ;for piece
        STA     SQUARE       ;from board
        RTS
;
;  GENRM: make the move, generate the replies, unmake the move
;
GENRM   JSR     MOVE         ;make move
        JSR     REVERSE      ;reverse board
        JSR     GNM          ;generate moves
        JSR     REVERSE      ;reverse back
;
;  UMOVE: routine to unmake a move made by MOVE
;
UMOVE   TSX                  ;unmake move
        STX     SP1
        LDX     SP2          ;exchange
        TXS                  ;stacks
        PLA                  ;moven
        STA     MOVEN
        PLA                  ;captured
        STA     PIECE        ;piece
        TAX
        PLA                  ;from square
        STA     BOARD,X
        PLA                  ;piece
        TAX
        PLA                  ;to square
        STA     SQUARE
        STA     BOARD,X
        JMP     STRV
;
;  MOVE: this routine moves PIECE to SQUARE, parameters are saved
;  in a stack to unmake the move later
;
MOVE    TSX
        STX     SP1          ;switch
        LDX     SP2          ;stacks
        TXS
        LDA     SQUARE
        PHA                  ;to square
        TAY
        LDX     #$21
CHECK   CMP     BOARD,X      ;check for
        BEQ     TAKE         ;capture
        DEX
        BPL     CHECK
TAKE    LDA     #$CC
        STA     BOARD,X
        TXA                  ;captured
        PHA                  ;piece
        LDX     PIECE
        LDA     BOARD,X
        STY     BOARD,X      ;from
        PHA                  ;square
        TXA
        PHA                  ;piece
        LDA     MOVEN
        PHA                  ;moven
STRV    TSX
        STX     SP2          ;switch
        LDX     SP1          ;stacks
        TXS                  ;back
        RTS
;
;***********************************************************************
;
;  JANUS directs the analysis by determining what should occur after
;  each move generated by GNM. X = STATE:
;
;    3    check the player's move (count it in LEGAL)
;    5-7  mate in two search (see STRATGY)
;    0,4,8,$C  count mobility and captures (as Microchess)
;    $FF-$FB   exchange tree (TREE)
;    $F8,$F9   ATTACK test
;
;***********************************************************************
;
JANUS   LDX     STATE
        CPX     #$03         ;STATE 3: player's move
        BNE     JAN5
        LDA     SQUARE       ;same to square
        CMP     DIS2
        BNE     JAN3X
        LDX     PIECE        ;and from square?
        LDA     BOARD,X
        CMP     DIS1
        BNE     JAN3X
        INC     LEGAL        ;found
JAN3X   RTS
;
;  STATE 5: an opponent reply. Can Chessmate mate after it?
;
JAN5    CPX     #$05
        BNE     JAN6
        STX     MATEF        ;5: no mate found
        INC     STATE        ;try all moves of Chessmate
        JSR     GENRM        ;with STATE 6
        DEC     STATE
        LDA     MATEF        ;keep the largest: one reply
        CMP     MATE2        ;without mate is enough
        BMI     JAN6X
        STA     MATE2
        RTS
;
;  STATE 6: a Chessmate move. Has the opponent any reply?
;
JAN6    CPX     #$06
        BNE     JAN7
        LDA     #$FF         ;no reply
        STA     REPLY
        INC     STATE        ;opponent moves with STATE 7
        JSR     GENRM
        DEC     STATE
        LDA     REPLY        ;a reply found: no mate
        BPL     JAN6X
        JSR     MOVE         ;no reply: is it check?
        LDA     #$08         ;see if Chessmate can
        STA     STATE        ;capture the king
        STA     WMAXC
        JSR     GNM
        JSR     UMOVE
        LDA     #$06
        STA     STATE
        LDA     WMAXC
        CMP     POINTS       ;king capture: mate!
        BNE     JAN6X
        LDA     #$FF
        STA     MATEF
JAN6X   RTS
;
;  STATE 7: the opponent has a reply. Stop the move generation:
;  remove PHP and the return addresses to SNGMV/LINE/PAWNMV and
;  JANUS from the stack and return from GNM.
;
JAN7    CPX     #$07
        BNE     NOCOUNT
        INC     REPLY
        PLA
        PLA
        PLA
        PLA
        PLA
        RTS
;
NOCOUNT CPX     #$FF         ;STATE $FF
        BEQ     TRFF
        BPL     COUNTS       ;0, 4, 8, $C
        JMP     TRNEG        ;other negative states
;
;  This routine counts occurrences, it depends upon STATE to index
;  the correct counters
;
COUNTS  INC     MOB,X        ;mobility
        LDA     PIECE        ;+ queens
        CMP     #$02         ;for two
        BEQ     CNTQ
        CMP     #$01
        BNE     NOQ
CNTQ    INC     MOB,X
;
NOQ     BVC     NOCAP
        LDY     CAPT         ;calculate
        LDA     POINTS-BK,Y  ;points captured
        CMP     MAXC,X       ;by this move
        BCC     LESS         ;save if
        STA     MAXC,X       ;best this state
;
LESS    CLC
        PHP                  ;add to
        ADC     CC,X         ;capture
        STA     CC,X         ;counts
        PLP
;
NOCAP   CPX     #$04
        BEQ     ON4
        BMI     TREE0        ;(=00 only)
        RTS
;
;  STATE 0 (opponent's reply): can an opponent pawn promote?
;
TREE0   LDA     PIECE        ;pawn?
        CMP     #$09
        BMI     TREE0A
        LDA     SQUARE       ;to rank 7?
        AND     #$70
        CMP     #$70
        BNE     TREE0A
        LDA     PIECE        ;yes: remember it
        STA     PROMP
        LDA     SQUARE
        STA     PROMS
TREE0A  BNE     TREE         ;(JMP)
;
;  Generate further moves for count and analysis
;
ON4     LDA     XMAXC        ;save actual
        STA     WCAP0        ;capture
        LDA     #$00         ;STATE=0
        STA     STATE
        JSR     MOVE         ;generate
        JSR     REVERSE      ;immediate
        JSR     GNMZ         ;reply moves
        JSR     REVERSE
;
        LDA     #$08         ;STATE=8
        STA     STATE        ;generate
        JSR     GNM          ;continuation
        JSR     UMOVE        ;moves
;
        JMP     STRATGY      ;final evaluation
;
;-----------------------------------------------------------------------
;
;  Exchange tree. If a piece has been captured by a trial move,
;  generate replies & evaluate the exchange gain/loss.
;  STATE goes 0, $FF, $FE ... down to DEPTH (level dependent).
;  TSUM,X / TBEST,X hold the minimax values per level.
;
;-----------------------------------------------------------------------
;
;  STATE $FF: Chessmate's answer to an opponent capture
;
;  The first answer found decides:
;  - a quiet king or queen move: follow the opponent's captures after
;    it, sum them in TGAIN (TFLAG = $80 marks this case)
;  - nothing was captured (level 8 quiet reply, value 0): one answer
;    is enough, stop the generation
;  TCNT stays $FF when there is no legal answer at all (TSAFE = 0)
;
TRFF    LDA     #$00
        STA     TGAIN
        INC     TCNT         ;first answer?
        BNE     TRFF2
        LDA     PIECE        ;by K or Q: look deeper
        CMP     #$03
        BMI     TRFF3
        LDY     TLAST        ;nothing was captured:
        BNE     TRFF2
        PLA                  ;stop the generation (as JAN7)
        PLA
        PLA
        PLA
        PLA
        RTS
;
TRFF2   BVS     TREE         ;capture: go deeper
TRFFX   RTS
;
TRFF3   LDA     #$80         ;capture: go deeper
        BVS     TREE
        STA     TFLAG        ;quiet move: flag it and
        LDA     #$00         ;go deeper with value 0
        INY                  ;(Y = PIECE+1, not the king)
        BVC     TRVAL        ;(JMP)
;
;  STATE $F8, $F9 (ATTACK) and $FE ... $FB
;
TRNEG   CPX     #$F9
        BEQ     TRATT
        CPX     #$F8
        BNE     TREE
TRATT   BVC     TRFFX        ;ATTACK: only captures
        JMP     ATTCHK
;
TREE    LDY     CAPT         ;captured piece
        CPX     XSRCH        ;STATE 0 and level 8?
        BNE     TREE1
        BVC     TRQUIE       ;quiet move
        BVS     TREE2        ;capture
TREE1   BVC     TRFFX        ;no cap
        CPY     #BKP         ;pawns are not followed
        BPL     TRFFX
        BMI     TREE2
;
;  Level 8: quiet replies to squares beyond the rank in front of the
;  opponent's king are also followed (with value 0)
;
TRQUIE  LDA     LEVEL
        CMP     #$07
        BNE     TRFFX
        LDA     BK
        SEC
        SBC     #$10
        AND     #$70
        CMP     SQUARE
        BCS     TRFFX
        LDY     #$10         ;value 0
;
TREE2   LDA     POINTS-BK,Y  ;value captured
TRVAL   STA     BCAP0,X      ;save the capture of this level
        STA     TLAST
        CPX     #$FE
        BNE     TREE3
        CLC
        ADC     TGAIN
        STA     TGAIN
TREE3   DEC     STATE        ;next level
        CPY     #BK          ;king captured: stop
        BEQ     UPTREE
        LDX     DEPTH        ;deep enough: stop
        CPX     STATE
        BEQ     UPTREE
        LDX     STATE
        CPX     #$FF
        BNE     TREE4
        STX     TCNT         ;level $FF: reset counters
        INX
        STX     TFLAG
TREE4   JSR     GENRM        ;generate further captures
        LDX     STATE
        CPX     #$FE
        BNE     TREE5
        LDA     TFLAG
        BPL     UPTREE
        LDA     TGAIN        ;keep the largest gain
        CMP     TMAX
        BCC     TREE5
        STA     TMAX
TREE5   CPX     #$FF
        BNE     UPTREE
        LDA     TFLAG        ;threat flag
        BPL     TREE6
        STA     TREAT
TREE6   LDX     TCNT         ;no legal answer found:
        BPL     UPTREE
        INX                  ;TSAFE = 0
        STX     TSAFE
;
;  Back up one level: odd levels take the maximum, even levels the
;  minimum of the running sum and the best so far
;
UPTREE  INC     STATE
        LDA     STATE
        TAX
        LSR     A
        BCC     UPEVEN
        CLC
        LDA     BCAP0,X
        ADC     TSUM,X
        CMP     TBEST,X
        BMI     UPODD1
        STA     TBEST,X
UPODD1  LDA     #$00
        BEQ     UPX
UPEVEN  SEC
        LDA     TSUM,X
        SBC     BCAP0,X
        CMP     TBEST,X
        BPL     UPEV1
        STA     TBEST,X
UPEV1   LDA     #$00
UPX     STA     TSUM,X
        RTS
;
;***********************************************************************
;
;  STRATGY: assign a value to the move under consideration and keep
;  it if it is the best so far. The value is 16 bits: VALUE (high,
;  $80 = even) decides first, VALUEL (low) holds the fine points.
;  Counts used (see the count table):
;    WCAP0      value captured by the move itself
;    TBEST      result of the exchange on the board
;    Bxxx       opponent's replies after the move (STATE 0)
;    Wxxx       Chessmate's moves after the move (STATE 8)
;    Pxxx       Chessmate's moves before the move (STATE $C)
;
;***********************************************************************
;
;  Continuation of sub STRATGY in Microchess: checks for check or
;  checkmate and assigns value to move
;
STRATGY LDX     BMAXC        ;can opponent cap
        CPX     POINTS       ;my king?
        BNE     NOCHEK
        LDA     #$00         ;gulp!
        STA     VALUE        ;dumb move!
        JMP     PUSH
;
NOCHEK  LDX     BMOB         ;is opponent
        BNE     ST1          ;unable to
        LDX     WMAXC        ;move and
        CPX     POINTS       ;king in ch?
        BNE     ST1
        LDA     #$FF         ;yes! mate
        STA     VALUE
        JMP     PUSH
;
;  En passant capture: the move captures a pawn
;
ST1     LDA     PIECE        ;pawn
        CMP     #$09
        BMI     ST2
        LDA     SQUARE       ;to the en passant square?
        CMP     EPSQ
        BNE     ST2
        LDA     #$01         ;value of the pawn (/2)
        STA     WCAP0
;
;  Material: VALUE = 2*(WCAP0 + exchange result) + $80
;
ST2     LDA     WCAP0
        CLC
        ADC     #$40
        ADC     TBEST
        ASL     A
        STA     VALUE
        LDA     TSAFE        ;an opponent capture leaves
        BNE     ST3          ;Chessmate without a legal
        LDA     #$10         ;answer: very bad
        STA     VALUE
;
;  VALUEL = 2*($20 + WCC + WCAP0 - PCC - value of the piece moved):
;  attacks after the move against before the move
;
ST3     LDA     #$20
        CLC
        ADC     WCC
        ADC     WCAP0
        SEC
        SBC     PCC
        LDX     PIECE
        SBC     POINTS,X
        ASL     A
        STA     VALUEL
;
;  Threats: $28 + WCC + WMAXC + piece value - BCC - 2*BMAXC
;
        LDA     #$28
        CLC
        ADC     WCC
        ADC     WMAXC
        LDX     PIECE
        ADC     POINTS,X
        SEC
        SBC     BCC
        SBC     BMAXC
        SBC     BMAXC
        BCC     ST4          ;underflow prevention
        JSR     ADDV
;
;  Mobility: ($50 + WMOB - PMOB - BMOB) / 2
;
ST4     LDA     #$50
        CLC
        ADC     WMOB
        SEC
        SBC     PMOB
        SBC     BMOB
        BCC     ST5          ;underflow prevention
        LSR     A
        JSR     ADDV
;
;  Defence: $10 + WDEF - PDEF
;
ST5     LDA     #$10
        ADC     WDEF
        SEC
        SBC     PDEF
        JSR     ADDV
        LDA     TREAT        ;threat in the exchange tree
        BPL     ST6
        LDA     #$38
        JSR     SUBV
;
ST6     LDA     TMAX         ;opponent wins material in
        BEQ     ST7          ;the exchange: -1, much: -3
        DEC     VALUE
        CMP     #$07
        BMI     ST7
        DEC     VALUE
        DEC     VALUE
;
;  Do not move the same piece back and forth
;
ST7     LDA     PIECE
        CMP     LASTP2       ;piece moved two moves ago
        BEQ     ST8
        CMP     LASTP1       ;piece moved last time
        BNE     ST10
        BEQ     ST9
ST8     LDA     SQUARE       ;back to the same square
        CMP     LASTM2
        BNE     ST9
        LDA     #$20
        JSR     SUBV
ST9     LDA     #$10
        JSR     SUBV
;
;  Material balance of the position (both sides, all pieces)
;
ST10    LDA     #$00
        CLC
        LDX     #$10
ST11    LDY     BOARD,X      ;Chessmate's pieces
        BMI     ST12
        ADC     POINTS,X
ST12    DEX
        BPL     ST11
        LDX     #$10
        SEC
ST13    LDY     BK,X         ;minus the opponent's
        BMI     ST14
        SBC     POINTS,X
ST14    DEX
        BPL     ST13
        CMP     #$F5         ;far behind:
        BMI     ST16         ;no repetition test
;
;  Repetition: if this move and the last moves repeat the moves in
;  the game record, VALUE - 6 (a draw is not wanted)
;
        PHA
        LDX     PIECE        ;from square
        LDA     BOARD,X
        LDX     #$03
        JSR     RECCMP
        BNE     ST15
        LDX     #$08
        JSR     RECCMP
        BNE     ST15
        LDX     #$0B
        JSR     RECCMP
        BNE     ST15
        LDA     SQUARE       ;to square
        LDX     #$04
        JSR     RECCMP
        BNE     ST15
        LDX     #$07
        JSR     RECCMP
        BNE     ST15
        LDX     #$0C
        JSR     RECCMP
        BNE     ST15
        LDA     PFROM        ;player's last move
        EOR     #$77
        LDX     #$05
        JSR     RECCMP
        BNE     ST15
        LDX     #$0A
        JSR     RECCMP
        BNE     ST15
        LDA     PTO
        EOR     #$77
        LDX     #$06
        JSR     RECCMP
        BNE     ST15
        LDX     #$09
        JSR     RECCMP
        BNE     ST15
        LDA     VALUE        ;repetition
        SEC
        SBC     #$06
        STA     VALUE
;
;  Ahead in material: exchanging pieces is good
;
ST15    PLA
        CMP     #$00
        BMI     ST16
        LDA     WCAP0        ;a capture
        BEQ     ST17
        LDA     VALUE        ;that does not lose
        CMP     #$80
        BMI     ST17
        LDA     #$18
        JSR     ADDV
        JMP     ST17
;
;  Behind in material: stalemate is good
;
ST16    LDX     BMOB         ;opponent cannot move
        BNE     ST17
        CMP     #$F6
        BMI     ST17
        LDA     #$90         ;stalemate
        STA     VALUE
        JMP     PUSH
;
;  RECCMP: compare A with the game record entry X places back
;
RECCMP  LDY     RECPTR
RECC1   DEY
        BPL     RECC2
        LDY     #$1F         ;wrap around
RECC2   DEX
        BNE     RECC1
        CMP     RSRAM,Y
        RTS
;
;  Development: a piece (not the king) leaves the back rank
;
ST17    LDX     PIECE
        BEQ     ST18
        LDA     BOARD,X
        AND     #$70
        BNE     ST18
        LDA     SQUARE
        AND     #$70
        BEQ     ST18
        LDA     #$30
        JSR     ADDV
;
;  Opponent pawn may promote: test the promotion square after this
;  move. Not attacked by Chessmate: VALUE - $A. Always VALUEL - $50.
;
ST18    LDA     PROMP
        BMI     ST20
        JSR     MOVE         ;make the move
        LDA     CAPT
        PHA
        JSR     REVERSE      ;opponent's side
        LDX     PROMP        ;put the pawn on the
        LDA     BOARD,X      ;promotion square
        PHA
        LDA     PROMS
        STA     BOARD,X
        TXA                  ;is it attacked?
        JSR     ATTACK
        LDX     PROMP        ;pawn back
        PLA
        STA     BOARD,X
        JSR     REVERSE
        PLA
        STA     CAPT
        JSR     UMOVE        ;unmake the move
        LDA     INCHEK
        BPL     ST19
        LDA     VALUE
        SEC
        SBC     #$0A
        STA     VALUE
ST19    LDA     #$50
        JSR     SUBV
;
;  More attacks than before the move
;
ST20    LDA     WCC
        SEC
        SBC     PCC
        CMP     #$10
        BMI     ST21
        PHA
        LDA     #$10
        JSR     ADDV
        PLA
        SEC
        LDX     PIECE        ;more than the piece is worth
        SBC     POINTS,X
        BMI     ST21
        LDA     #$10
        JSR     ADDV
;
;  Move to the square the opponent has just moved to
;
ST21    LDA     SQUARE
        CMP     PTO
        BNE     ST22
        LDA     #$38
        JSR     ADDV
;
;  Pawn moves
;
ST22    LDX     PIECE
        CPX     #$09
        BPL     ST23
        JMP     ST30
;
ST23    SEC                  ;double step next to an
        LDA     SQUARE       ;opponent pawn: en passant
        SBC     BOARD,X      ;possible, VALUE - 3
        CMP     #$20
        BNE     ST26
        LDA     SQUARE
        CLC
        ADC     #$01         ;pawn on the right?
        LDX     #$08
ST24    CMP     BKP,X
        BEQ     ST25
        DEX
        BPL     ST24
        SEC                  ;pawn on the left?
        SBC     #$02
        LDX     #$08
ST24A   CMP     BKP,X
        BEQ     ST25
        DEX
        BPL     ST24A
        BMI     ST26
ST25    LDA     VALUE
        SEC
        SBC     #$03
        STA     VALUE
;
ST26    LDX     PIECE        ;the centre pawns (d2/e2)
        LDA     BOARD,X
        CMP     #$13
        BEQ     ST27
        CMP     #$14
        BNE     ST28
ST27    LDA     #$20
        JSR     ADDV
;
ST28    LDA     SQUARE       ;to the centre
        CMP     #$33
        BEQ     ST29C
        CMP     #$34
        BEQ     ST29C
        CMP     #$43
        BEQ     ST29C
        CMP     #$44
        BEQ     ST29C
        LDX     TBEST        ;pawn not safe: no bonus
        BNE     ST30
        AND     #$70         ;rank 7, 6 or 5
        CMP     #$70
        BEQ     ST29
        CMP     #$60
        BEQ     ST29B
        CMP     #$50
        BEQ     ST29C
        BNE     ST30
;
ST29    JSR     MOVE         ;promotion: is the new queen
        LDA     PIECE        ;attacked?
        JSR     ATTACK
        JSR     UMOVE
        LDA     INCHEK
        BPL     ST30
        LDA     VALUE        ;no: VALUE + $10
        CLC
        ADC     #$10
        STA     VALUE
ST29B   LDA     #$10
        JSR     ADDV
ST29C   LDA     #$15
        JSR     ADDV
;
;  Open files: a queen or rook (piece 1-4) to a file without a
;  Chessmate pawn
;
ST30    LDA     SQUARE
        AND     #$07
        STA     TEMP         ;file
        LDX     #$07
ST31    LDA     BOARDP,X     ;own pawn on the file?
                            ;(a captured pawn, $CC, counts as file 4)
        AND     #$07
        CMP     TEMP
        BEQ     ST35
        DEX
        BPL     ST31
        LDX     PIECE
        BEQ     ST35         ;not the king
        CPX     #$05         ;queen or rook?
        BPL     ST35
        LDA     BOARD,X      ;already on this file
        AND     #$07
        CMP     TEMP
        BEQ     ST33
        LDX     #$07         ;opponent pawn on the file?
ST32    LDA     BKP,X
        AND     #$07
        CMP     TEMP
        BEQ     ST33
        DEX
        BPL     ST32
        LDX     PIECE        ;open file: a rook to the
        CPX     #$03         ;file of opponent's king and
        BMI     ST33         ;queen: VALUE + $A
        LDA     BK
        AND     #$0F
        CMP     TEMP
        BNE     ST33
        LDA     BKQ
        AND     #$0F
        CMP     TEMP
        BNE     ST33
        LDA     VALUE
        CLC
        ADC     #$0A
        STA     VALUE
ST33    LDA     #$20
        JSR     ADDV
        LDX     #$04         ;another queen or rook on
ST34    LDA     BOARD,X      ;the same file
        AND     #$07
        CMP     TEMP
        BNE     ST34A
        CPX     PIECE
        BEQ     ST34A
        BNE     ST34B
ST34A   DEX
        BPL     ST34
        BMI     ST35
ST34B   LDA     #$10
        JSR     ADDV
;
;  Queen or rook to rank 7 or 8 (the opponent's ranks 2 and 1)
;
ST35    LDA     PIECE
        BEQ     ST36
        CMP     #$05
        BPL     ST36
        LDA     SQUARE
        AND     #$60
        CMP     #$60
        BNE     ST36
        LDA     #$18
        JSR     ADDV
;
;  Pieces (not king, not pawns) near the opponent's king are better
;
ST36    LDA     PIECE
        BEQ     ST37
        CMP     #$09
        BPL     ST37
        LDA     BK           ;distance to the king
        JSR     DIST
        ASL     A            ;* 2
        JSR     SUBV
;
;  Rook moves: remember the back rank squares a rook can reach with
;  a quiet move. They are used to decide on castling.
;
ST37    LDA     PIECE
        CMP     #$03
        BEQ     ST38
        CMP     #$04
        BNE     ST40
ST38    LDA     VALUE        ;quiet move
        CMP     #$80
        BMI     ST40
        CMP     #$82
        BPL     ST40
        LDA     WCAP0        ;no capture
        BNE     ST40
        LDA     BMAXC        ;opponent cannot capture much
        CMP     #$05
        BPL     ST40
        LDA     SQUARE
        CMP     #$01
        BNE     ST39A
        STA     CSQ1
ST39A   CMP     #$02
        BNE     ST39B
        STA     CSQ2
ST39B   CMP     #$06
        BNE     ST39C
        STA     CSQ6
ST39C   CMP     #$05
        BNE     ST39D
        STA     CSQ5
ST39D   CMP     #$04
        BNE     ST39E
        STA     CSQ4
ST39E   CMP     #$03
        BNE     ST40
        STA     CSQ3
;
;  Queen: do not bring her out early
;
ST40    LDX     PIECE
        CPX     #$02
        BNE     ST42
        LDX     MOVNUM
        CPX     #$05         ;moves 1-4: -$28
        BPL     ST41
        LDA     #$20
        JSR     SUBV
ST41    CPX     #$09         ;moves 1-8: -$08
        BPL     ST42
        LDA     #$08
        JSR     SUBV
;
;  Knights: not to the edge, develop from the back rank
;
ST42    LDX     PIECE
        CPX     #$07
        BEQ     ST43
        CPX     #$08
        BNE     ST45
ST43    LDA     SQUARE
        AND     #$0F
        CMP     #$00
        BEQ     ST44
        CMP     #$07
        BNE     ST44A
ST44    LDA     #$10
        JSR     SUBV
ST44A   LDA     BOARD,X
        AND     #$70
        CMP     #$00
        BNE     ST45
        LDA     #$08
        JSR     ADDV
;
;  King: stay close to the own pawns. In the endgame (opponent has
;  little material) go to the centre, otherwise do not move.
;
ST45    LDX     PIECE
        BNE     ST48
        JSR     PAWND        ;distance to the pawns, to
        PHA                  ;square
        LDA     SQUARE
        PHA
        LDA     BOARD        ;from square
        STA     SQUARE
        JSR     PAWND
        PLA
        STA     SQUARE
        PLA
        SEC                  ;closer: + 4 * difference
        SBC     TFLAG
        BCS     ST46
        EOR     #$FF
        ASL     A
        ASL     A
        JSR     ADDV
;
ST46    LDX     #$09         ;opponent's material
        LDA     #$00         ;(pieces 1-9)
        CLC
ST46A   LDY     BK,X
        BMI     ST46B
        ADC     POINTS,X
ST46B   DEX
        BNE     ST46A
        CMP     #$10         ;endgame?
        BPL     ST47
        LDA     #$44         ;distance to the centre
        JSR     DIST
        STA     TFLAG
        LDA     #$20
        SEC
        SBC     TFLAG
        JSR     ADDV
        JMP     ST48
ST47    LDA     #$30         ;middle game: do not move
        JSR     SUBV         ;the king
;
;  Opponent has only 1 or 2 replies: search for a mate in two.
;  STATE 5 for each reply, 6 for each Chessmate answer, 7 for the
;  opponent's answers to that (see JANUS).
;
ST48    LDA     BMOB
        CMP     #$03
        BCS     PUSH
        LDA     #$FD
        STA     MATE2
        LDA     #$05
        STA     STATE
        LDA     WMAXC
        PHA
        JSR     GENRM
        PLA
        STA     WMAXC
        LDA     MATE2        ;all replies are mated:
        CMP     #$FF
        BNE     PUSH
        LDA     #$F0         ;very good
        STA     VALUE
;
;  PUSH: the value of the move is compared to the best move and
;  replaces it if it is better
;
PUSH    LDX     #$04         ;restore
        STX     STATE        ;STATE=4
        LDA     VALUE        ;is this best
        CMP     BESTV        ;move so far?
        BCC     RETP
        BNE     PUSH1
        LDA     VALUEL
        CMP     BESTVL
        BCC     RETP
        BEQ     RETP
PUSH1   LDA     VALUE        ;yes!
        STA     BESTV
        LDA     VALUEL
        STA     BESTVL
        LDA     PIECE        ;save it
        STA     BESTP
        LDA     SQUARE
        STA     BESTM
        LDA     WMAXC        ;check?
        STA     CHECKV
        LDA     BESTV        ;mate: stop thinking
        CMP     #$FF
        BNE     RETP
        JMP     BESTMV
;
RETP    LDA     #$00         ;clear for the next move
        STA     TREAT
        STA     TLAST
        STA     TMAX
        STA     TBEST
        LDA     #$05
        STA     TSAFE
        JMP     SHOWCK       ;show the clocks and RTS
;
;  ADDV: VALUE/VALUEL + A
;
ADDV    CLC
        ADC     VALUEL
        STA     VALUEL
        LDA     VALUE
        ADC     #$00
        STA     VALUE
        RTS
;
;  SUBV: VALUE/VALUEL - A
;
SUBV    SEC
        STA     TEMP
        LDA     VALUEL
        SBC     TEMP
        STA     VALUEL
        LDA     VALUE
        SBC     #$00
        STA     VALUE
        RTS
;
;  DIST: distance between square A and SQUARE
;        (difference in ranks + difference in files)
;
DIST    PHA
        LSR     A            ;rank
        LSR     A
        LSR     A
        LSR     A
        STA     TEMP
        LDA     SQUARE
        LSR     A
        LSR     A
        LSR     A
        LSR     A
        SEC
        SBC     TEMP
        BCS     DIST1
        EOR     #$FF         ;absolute value
        ADC     #$01
DIST1   STA     TEMP
        PLA                  ;file
        AND     #$07
        STA     TEMP2
        LDA     SQUARE
        AND     #$07
        SEC
        SBC     TEMP2
        BCS     DIST2
        EOR     #$FF         ;absolute value
        ADC     #$01
DIST2   CLC
        ADC     TEMP
        RTS
;
;  PAWND: sum of the distances from SQUARE to the pieces 10-17
;  (pawns 10-16 and, as written, the opponent's king; pawn 9 is not
;  counted). Result in A and TFLAG.
;
PAWND   LDA     #$00
        STA     TFLAG
        LDX     #$08
PAWND1  LDA     BOARDP,X
        BMI     PAWND2
        JSR     DIST
        CLC
        ADC     TFLAG
        STA     TFLAG
PAWND2  DEX
        BNE     PAWND1
        LDA     TFLAG
        RTS
;
;***********************************************************************
;
;  TABLES
;
;***********************************************************************
;
NOVAL   .BYTE   $00          ;value 0 (POINTS-BK+$10)
;
;  POINTS: value of the pieces K, Q, Q, R, R, B, B, N, N, P x 8
;
POINTS  .BYTE   $13,$12,$12,$0A,$0A,$06,$06,$05
        .BYTE   $05,$02,$02,$02,$02,$02,$02,$02
        .BYTE   $02
;
;  MOVEX: move directions 1-16 (entry 0 not used)
;    1-4  orthogonal (rook)      5-8  diagonal (bishop)
;    9-16 knight                 5,6  pawn captures, 4 pawn ahead
;
MOVEX   .BYTE   $00,$F0,$FF,$01,$10,$11,$0F,$EF,$F1
        .BYTE   $DF,$E1,$EE,$F2,$12,$0E,$1F,$21
;
;  SETW: start position, Chessmate white (as Microchess), 17 pieces
;  per side: K, spare Q ($CC = not on the board), Q, R, R, B, B,
;  N, N, P x 8
;
SETW    .BYTE   $03,$CC,$04,$00,$07,$02,$05,$01,$06
        .BYTE   $10,$17,$11,$16,$12,$15,$14,$13
        .BYTE   $73,$CC,$74,$70,$77,$72,$75,$71,$76
        .BYTE   $60,$67,$61,$66,$62,$65,$64,$63
;
;  Level parameters, level 1-8
;
;  LVCKLO, LVCKHI: check test for CKLO <= STATE < CKHI
;    levels 1-4: never, 5-6: STATE 0-7, 7-8: also STATE $FF
;  LVDEPT: depth of the exchange tree
;  LVXSRC: $00 = also follow quiet moves in the tree (level 8)
;
LVCKLO  .BYTE   $00,$00,$00,$00,$00,$00,$FF,$FF
LVCKHI  .BYTE   $00,$00,$00,$00,$08,$08,$08,$08
LVDEPT  .BYTE   $FF,$FD,$FC,$FB,$FB,$FB,$FB,$FB
LVXSRC  .BYTE   $55,$55,$55,$55,$55,$55,$55,$00
;
;  PSYM: piece symbols for the verify mode (B), digits 1,2 of the
;  display. Chessmate's pieces: blank + type, player's pieces: "-" +
;  type. 1 pawn, 2 knight, 3 bishop, 5 rook, 8 queen, 9 king
;
PSYM    .BYTE   $09,$08,$08,$05,$05,$03,$03,$02,$02
        .BYTE   $01,$01,$01,$01,$01,$01,$01,$01
        .BYTE   $F9,$F8,$F8,$F5,$F5,$F3,$F3,$F2,$F2
        .BYTE   $F1,$F1,$F1,$F1,$F1,$F1,$F1,$F1
;
;***********************************************************************
;
;  DISPLAY, KEYBOARD AND SOUND
;  (inspired by the KIM-1 monitor routines SCAND, AK and CONVD)
;
;***********************************************************************
;
;  SCAND: show DIS1, DIS2 on the 4 digits, once.
;  Move mode (DMODE bit 7 = 0): the first digit of each pair is a
;  letter (TABLE+0..$F), the second a digit (TABLE+$10..$1F), 0 is
;  blank. Clock mode (bit 7 = 1): all four are digits.
;  Bit 7 of LEDS goes to PA7 (the "Chessmate loses" LED), bits 3, 4
;  stay on port B.
;
SCAND   LDA     #$FF         ;port A outputs
        STA     PADD
        LDX     LEDS         ;digit 0 + LED bits
        LDA     DIS1
        JSR     SCAN2
        LDA     DIS2
SCAN2   PHA                  ;two digits
        LSR     A
        LSR     A
        LSR     A
        LSR     A
        BIT     DMODE        ;clock mode?
        BPL     SCAN3
        JSR     CONVDG       ;digit
        BEQ     SCAN4        ;(JMP)
SCAN3   JSR     CONVD        ;letter
SCAN4   PLA
        AND     #$0F
        BIT     DMODE        ;clock mode?
        BMI     CONVDG       ;digit
        AND     #$0F
        BEQ     CONVS        ;0 is blank
CONVDG  CLC                  ;digit table
        ADC     #$10
CONVD   TAY                  ;lookup conversion
        LDA     TABLE,Y
CONVS   BIT     LEDS         ;PA7: lose LED
        BMI     CONVL
        AND     #$7F
        .BYTE   $2C          ;BIT abs: skip the next instruction
CONVL   ORA     #$80
        LDY     #$00
        STY     SAD          ;turn off segments
        STX     SBD          ;output digit enable
        STA     SAD          ;output segments
        INX                  ;next digit
        LDY     #$7F         ;delay 500 cycles
CONVD1  DEY
        BNE     CONVD1
        RTS
;
;  GETKYC: get a key, the display shows the clocks
;  GETKEY: get a key, the display shows DIS1/DIS2
;  Waits for a new key (debounce with OLDKY), plays the key sound and
;  returns the key code in A.
;
GETKYC  SEC                  ;clock mode
        .BYTE   $24          ;BIT zp: skip CLC
GETKEY  CLC                  ;move mode
        ROR     DMODE
GETK1   JSR     SHOW         ;display
        JSR     KEYSCN       ;get key
        CMP     OLDKY        ;same key
        BEQ     GETK1        ;(debounce)
        STA     OLDKY
        CMP     #$00         ;no key
        BEQ     GETK1
;
;  TUNE: four tones, pitch A, 2A, 4A, 8A (each key sounds different)
;
TUNE    DEC     SNDCNT       ;$FF
TUNE1   JSR     TONE
        ASL     A            ;one octave up
        LSR     SNDCNT
        LSR     SNDCNT
        BNE     TUNE1
        LDA     OLDKY
        RTS
;
;  PLAYBT: play byte A (a square of Chessmate's move) as two tunes,
;  high nibble then low nibble
;
PLAYBT  PHA
        LSR     A
        LSR     A
        LSR     A
        LSR     A
        JSR     PLAYN
        PLA
        AND     #$0F
PLAYN   JSR     TUNE
;
;  DLY64: show the display 64 times (move mode)
;
DLY64   TYA
        PHA
        LDY     #$40
DLY1    JSR     SHOWMD
        DEY
        BNE     DLY1
        BEQ     RESTY
;
;  KEYSCN: scan the keyboard. Rows 4 and 5 of the decoder, the keys
;  pull PA0-PA6 low. Returns the key code in A (0 = no key):
;    row 4: PA5 = 1 ... PA0 = 6
;    row 5: PA6 = 7, PA5 = 8, PA4 = 9, PA3 = $0A ... PA0 = $0D
;
KEYSCN  TYA
        PHA
        TXA
        PHA
        LDA     #$80         ;PA0-PA6 inputs
        STA     PADD
        LDX     #$FF         ;row 4
KEYS1   LDA     SAD          ;read twice, until stable
        CMP     SAD
        BNE     KEYS1
        ORA     #$80
        EOR     #$FF         ;key pressed?
        BNE     KEYS2
        CPX     #$06         ;second row done:
        BEQ     KEYS4        ;no key, A = 0
        INC     SBD          ;row 5
        LDX     #$06
        BNE     KEYS1
KEYS2   ASL     A            ;find the bit
        BCS     KEYS3
        INX
        BPL     KEYS2
KEYS3   TXA
KEYS4   STA     TEMP
KEYS5   LDA     #$04         ;decoder to row 4,
        ORA     LEDS         ;keep the LEDs
        STA     SBD
        PLA
        TAX
RESTY   PLA
        TAY
        LDA     TEMP
        RTS
;
;  SHOWCK: show the clocks once
;  SHOWMD: show DIS1/DIS2 once (move mode)
;  SHOW:   show the display once in the current mode. In clock mode
;          the clocks are copied to DIS1/DIS2 first.
;
SHOWCK  SEC                  ;clock mode
        .BYTE   $24          ;BIT zp: skip CLC
SHOWMD  CLC                  ;move mode
        ROR     DMODE
SHOW    TYA
        PHA
        TXA
        PHA
        BIT     DMODE
        BPL     SHOW1
        LDA     CLOCK        ;white's minutes
        STA     DIS1
        LDA     CLOCK+1      ;black's minutes
        STA     DIS2
SHOW1   JSR     SCAND
        BEQ     KEYS5        ;(JMP) restore
;
;  BEEP: two tones $10 and two tones $08
;  TONE8: two tones $08
;  TONE2: two tones A
;  TONE: one tone, pitch A (higher value = higher pitch). The decoder
;  selects the speaker (output 6) and PB0 is toggled each time the
;  phase accumulator overflows. Length 8 x X loops (X as on entry,
;  0 = 256).
;
BEEP    LDA     #$10
        JSR     TONE2
TONE8   LDA     #$08
TONE2   JSR     TONE
TONE    STA     TEMP
        TYA
        PHA
        TXA
        PHA
        LDA     #$06         ;decoder output 6: speaker
        ORA     LEDS
        STA     SBD
        LDY     #$08
        LDA     TEMP
TONE1   CLC                  ;phase + pitch
        ADC     TEMP
        PHA
        ROL     A            ;carry -> bit 0
        AND     #$01
        EOR     SBD          ;toggle PB0 (output 6 <-> 7)
        STA     SBD
        PLA
        DEX
        BNE     TONE1
        DEY
        BNE     TONE1
        BEQ     KEYS5        ;(JMP) restore
;
;  TABLE: LED segment table (bit 0 = a ... bit 6 = g)
;  0-$F: letters (move mode, first digit), $10-$1F: digits
;
TABLE   .BYTE   $00,$77,$7C,$39,$5E,$79,$71,$3D ;blank A b C d E F G
        .BYTE   $76,$00,$53,$00,$00,$40,$08,$40 ;H blank ? blank blank - _ -
        .BYTE   $3F,$06,$5B,$4F,$66,$6D,$7D,$07 ;0 1 2 3 4 5 6 7
        .BYTE   $7F,$6F,$53,$00,$00,$40,$08,$00 ;8 9 ? blank blank - _ blank
        .BYTE   $00,$00
;
;  Version
;
        .TEXT   "CHESSMATE 7.5"
        .BYTE   $00,$00,$00,$00,$00
;
;  6502 vectors
;
        .WORD   $0000        ;NMI (not used)
        .WORD   COLD         ;RESET
        .WORD   IRQ          ;IRQ/BRK: chess clock
;
        .END

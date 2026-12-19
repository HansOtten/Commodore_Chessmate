;***********************************************************************
;
;  CHESSVT.ASM - Commodore Chessmate for the KIM-1 with a VT100 terminal
;  KIM-1 VT100 version 2
;  Hans Otten, 2026 with the help of Claude
;
;  Microchess 1.5 by Peter Jennings, Commodore Chessmate 1978
;
;  The Chessmate engine from CHESSMATE.ASM (reconstructed source of
;  the 4K ROM, Hans Otten) with the opening book of OPENBOOK.ASM
;  (6530-024 RRIOT ROM) included.
;
;  KIM-1 VT100 version, Hans Otten, 2026. Version 2 has the screen of
;  the Q-Chess, Usurpator II and MicroChess VT100 versions:
;  - the board with the dark squares in reverse video (solid), the
;    pieces as colour and letter (WP, BK), algebraic labels, the
;    player's side at the bottom
;  - moves typed as e2e4 RETURN, the VT100 part checks the move
;    (castling, en passant and promotion included) and finds the
;    move Chessmate made
;  - check, checkmate and stalemate are shown for both sides
;  - no sound and no chess clocks, there is no interrupt routine
;  - the opening book and the game record (RRIOT ROM and RAM in the
;    Chessmate) are normal tables in this program
;  - the random number that picks the opening is a counter of the
;    characters sent and received (the Chessmate reads the RRIOT timer)
;  - the move stack (STACK2) starts at $01A0 instead of $01B8, page 1
;    is not shared with page zero on the KIM-1
;
;  The Chessmate engine is unchanged, apart from:
;  - the display and keyboard routines and the command loop are
;    replaced by the VT100 part (the player's move is checked there,
;    not with the move generator, STATE 3 is not used any more)
;  - the end of the move (SHOWMV) only records it and returns to
;    the VT100 part (CMREC)
;  - FIX: Chessmate castles only when it is legal (CSTOK): the king
;    and the rook have not moved, the king is not in check and does
;    not pass or land on an attacked square
;
;  Start: ORIGIN ($2000), KIM-1 in TTY mode, terminal 80x24 VT100
;
;  Memory use:
;    $0000-$00BF  page zero, the engine
;    $00CC-$00CD  page zero, VT100 text pointer
;    $00D1        page zero, random counter
;    $01A0-$01FF  stack and move stack
;    $2000-       program, tables, opening book and RAM, see the end
;                 of the listing (RAM needed $2000-$3FFF)
;
;  Build: ptasm -65 -x3 -g1 -s -l "CHESSVT.ASM" "CHESSVT.pap"  "CHESSVT.lst" "CHESSVT.sym"
;  PTASM is on https://github.com/hansotten/ptasm 
;
;  Keys (upper or lower case):
;    e2e4 RET   your move (castling: the king two squares)
;    BS         back one key
;    N          new game, you play white
;    S          swap sides: Chessmate takes your pieces and moves
;               (at the start of a game: Chessmate plays white and
;               uses its opening book)
;    L          level 1-8 (next level)
;    R          redraw the screen
;    Q          quit to the KIM-1 monitor
;    Promotion: after the move Q, R, B or N. The spare queen is
;    always there for the first queen, other pieces must have been
;    captured.
;
;***********************************************************************
;
ORIGIN  .EQU    $2000        ;load address
;
;  KIM-1 monitor
;
OUTCH   .EQU    $1EA0        ;print A on TTY, changes A
GETCH   .EQU    $1E5A        ;get char from TTY in A
                             ;(the KIM-1 echoes the character)
KIMMON  .EQU    $1C4F        ;monitor START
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
;  Between the moves the board is seen by Chessmate. SIDE = $70 if
;  Chessmate plays black, $07 if it plays white:
;    square = (8 * (rank-1) + file) as $RF EOR SIDE  (a = file 0)
;
;***********************************************************************
;
;  ZERO PAGE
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
LEGALC  .EQU    $57          ;player move found in the move list
                            ;(STATE 3, not used in this version)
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
LEDS    .EQU    $78          ;status bits (the LEDs of the Chessmate)
CHECKV  .EQU    $79          ;WMAXC of the best move (=king: check)
PROMP   .EQU    $81          ;opponent pawn that can promote, $FF none
PROMS   .EQU    $82          ;square where it promotes
DIS1    .EQU    $83          ;display digits 1,2 (STATE 3 only)
DIS2    .EQU    $84          ;display digits 3,4
CKLO    .EQU    $85          ;check test only if CKLO <= STATE
CKHI    .EQU    $86          ;and STATE < CKHI
DEPTH   .EQU    $87          ;exchange tree depth limit
XSRCH   .EQU    $88          ;0: also search quiet replies (level 8)
LEVEL   .EQU    $89          ;level 0-7 (displayed as 1-8)
TREAT   .EQU    $8A          ;negative: threat found in the tree
;
;  Second stack: Microchess uses two stacks. The normal stack starts at
;  $01FF and grows down; the move stack (MOVE/UMOVE) starts at $01A0
;  (Chessmate: $01B8, its 256 bytes of RAM are page zero and page 1 at
;  the same time).
;
STACK2  .EQU    $A0
;
;  page zero, VT100 part ($C0-$DF are not used by the engine)
;
VPTR    .EQU    $CC          ;text pointer, 2 bytes
RNDCNT  .EQU    $D1          ;random: characters sent and received
;
;  screen layout
;
BCOL    .EQU    5            ;board: first column
BROW    .EQU    3            ;board: first row
PCOL    .EQU    52           ;panel: first column
VALX    .EQU    60           ;column of the values in the panel
ROWYOU  .EQU    6            ;row of "You" (colour)
ROWLAS  .EQU    9            ;row of "You" (last move)
ROWMOV  .EQU    12           ;row of "Move"
ROWKEY  .EQU    15           ;row of "Key"
ROWST   .EQU    16           ;row of the status text
;
;***********************************************************************
;
        .ORG    ORIGIN
;
START   LDX     #$FF
        TXS
        CLD
        LDA     #$03         ;level 4
        STA     VLEV
        JSR     NEWVT        ;a new game, the player has white
        JMP     VTMAIN
;
;----------------------------------------------------------------------
; CHESS: Chessmate has made its move (GO ends with JMP CHESS)
;----------------------------------------------------------------------
;
CHESS   LDX     #$FF
        TXS
        CLD
        LDA     VMODE
        CMP     #$01         ;Chessmate was thinking?
        BEQ     CH1
        JMP     VTMAIN
CH1     JSR     WHATMV       ;which move did it make?
        LDA     LCF          ;no move: Chessmate gives up
        BPL     CH2
        LDA     #STRES-STTAB
        JMP     GOVER
CH2     LDA     #$00
        STA     VMODE        ;now the player
        STA     STATUS
        LDA     #BK          ;can the player move?
        JMP     ENDCHK
;
;  ERROR: GO found no player move or a king is gone (does not happen
;  with the checked moves): back to the player
;
ERROR   LDA     #$00
        STA     VMODE
        JMP     VTMAIN
;
;----------------------------------------------------------------------
; VTMAIN: the player's turn
;----------------------------------------------------------------------
;
VTMAIN  LDX     #$FF
        TXS
        CLD
        LDA     #STACK2      ;move stack
        STA     SP2
        LDA     #$00
        STA     ENTN
        JSR     MKTAB
VM1     JSR     SHOWB        ;update the board
        JSR     SHOWP        ;and the panel
VMKEY   JSR     UPMOVE       ;the move being typed
        JSR     VKEY
        CMP     #'N'
        BNE     VM2
        JSR     NEWVT
        JMP     VTMAIN
VM2     CMP     #'R'
        BNE     VM3
        JSR     SCRINI
        JMP     VM1
VM3     CMP     #'Q'
        BNE     VM4
        LDX     #SCLS-STRS
        JSR     PUTS
        JMP     KIMMON
VM4     CMP     #'L'
        BNE     VM5
        INC     VLEV         ;next level, 1-8
        LDA     VLEV
        AND     #$07
        STA     VLEV
        JSR     SETLVL
        JMP     VM1
VM5     LDX     VMODE        ;game over: no more moves
        BEQ     VM6
        JMP     BADKEY
VM6     CMP     #'S'
        BNE     VM7
        JMP     SWAP
VM7     CMP     #$0D
        BNE     VM8
        JMP     ENTER
VM8     JMP     INPUT
;
BADKEY  LDA     #$07         ;BEL
        JSR     COUT
        JMP     VMKEY
;
;----------------------------------------------------------------------
; GOVER: the game is over, A = status text
;----------------------------------------------------------------------
;
GOVER   STA     STATUS
        LDA     #$02
        STA     VMODE
        JMP     VTMAIN
;
;----------------------------------------------------------------------
; SETLVL: the level parameters for level VLEV (0-7), as F n in the
; original
;----------------------------------------------------------------------
;
SETLVL  LDX     VLEV
        STX     LEVEL
        LDA     LVCKLO,X
        STA     CKLO
        LDA     LVCKHI,X
        STA     CKHI
        LDA     LVDEPT,X
        STA     DEPTH
        LDA     LVXSRC,X
        STA     XSRCH
        RTS
;
;----------------------------------------------------------------------
; NEWGAM: a new game as the NEW GAME key, but Chessmate plays white
; (as SETW), the opening book starts
;----------------------------------------------------------------------
;
NEWGAM  LDA     #$00         ;clear the variables of the engine
        LDX     #$C0
NG0     DEX
        STA     BOARD,X
        BNE     NG0
        LDA     #$05         ;exchange tree: piece is safe
        STA     TSAFE
        LDX     #$21         ;34 pieces
NG1     LDA     SETW,X
        STA     BOARD,X
        DEX
        BPL     NG1
        STX     CASTLE       ;$FF: Chessmate may castle
        LDA     #$07         ;Chessmate white
        STA     SIDE
        LDA     #$FF
        STA     COLOUR
        JMP     SETLVL
;
;----------------------------------------------------------------------
; NEWVT: a new game, the player has white
;----------------------------------------------------------------------
;
NEWVT   JSR     NEWGAM
        JSR     REVERSE      ;Chessmate plays black
        LDA     #$70
        STA     SIDE
        LDA     #$00
        STA     COLOUR
        STA     VMODE
        STA     STATUS
        LDX     #$21
NV1     STA     MOVED,X      ;nothing moved yet
        DEX
        BPL     NV1
        JSR     MKTAB
        LDA     #$01
        STA     MOVNO
        LDA     #$FF
        STA     EPT          ;no en passant
        STA     LPF          ;no moves yet
        STA     LCF
        STA     FRESH        ;a new game
        JMP     SCRINI
;
;----------------------------------------------------------------------
; SWAP: the S key. Chessmate takes the player's pieces and moves
;----------------------------------------------------------------------
;
SWAP    LDA     FRESH        ;no move made yet?
        BEQ     SW1
        JSR     NEWGAM       ;Chessmate plays white, with its book
        JMP     SW3
SW1     JSR     REVERSE      ;exchange the sides
        LDA     #$77
        EOR     SIDE
        STA     SIDE
        LDA     #$FF
        EOR     COLOUR
        STA     COLOUR
        LDA     #$F0         ;not in the book any more
        STA     BOOKST
        LDX     #$10         ;the moved flags change sides too
SW2     LDA     MOVED,X
        LDY     MOVED+BK,X
        STA     MOVED+BK,X
        TYA
        STA     MOVED,X
        DEX
        BPL     SW2
        LDA     #$FF         ;may Chessmate castle?
        LDX     MOVED
        BEQ     SW2A
        LDA     #$00
SW2A    STA     CASTLE
        LDA     #$00         ;no en passant for Chessmate
        STA     PIECE
SW3     JSR     MKTAB
        LDA     #$FF
        STA     EPT
        STA     LPF
        STA     LCF
        JSR     LABELS       ;the board turns
        JMP     THINKQ
;
;----------------------------------------------------------------------
; INPUT: the move is typed as e2e4 in ENTBUF, ENTN counts the keys
;----------------------------------------------------------------------
;
INPUT   CMP     #$08         ;BS
        BEQ     IN0
        CMP     #$5F         ;DEL (changed by VKEY)
        BEQ     IN0
        CMP     #$1B         ;ESC
        BNE     IN1
IN0     LDX     ENTN
        BEQ     IN9
        DEC     ENTN
        JMP     INOK
IN1     LDX     ENTN
        CPX     #$04         ;a whole move typed: start again
        BNE     IN2
        LDX     #$00
IN2     STA     TMP
        TXA
        AND     #$01
        BNE     IN3
        LDA     TMP          ;a letter A-H
        CMP     #'A'
        BCC     IN9
        CMP     #'I'
        BCS     IN9
        BCC     IN4
IN3     LDA     TMP          ;a digit 1-8
        CMP     #'1'
        BCC     IN9
        CMP     #'9'
        BCS     IN9
IN4     STA     ENTBUF,X
        INX
        STX     ENTN
INOK    LDA     STATUS       ;"not possible" goes away
        CMP     #STILL-STTAB
        BNE     INOK1
        LDA     #$00
        STA     STATUS
        JSR     SHOWST
INOK1   JMP     VMKEY
IN9     JMP     BADKEY
;
;----------------------------------------------------------------------
; ENTER: RETURN, check and make the player's move
;----------------------------------------------------------------------
;
ENTER   LDA     ENTN
        CMP     #$04
        BNE     IN9
        LDX     #$00         ;from square
        JSR     TYPSQ
        STA     LF
        LDX     #$02         ;to square
        JSR     TYPSQ
        STA     LT
        LDA     #BK          ;the player's side
        STA     LSIDE
        JSR     MKTAB
        JSR     LEGAL
        BCS     EN1
        LDA     #STILL-STTAB ;not possible
        STA     STATUS
        LDA     #$07
        JSR     COUT
        JMP     VTMAIN
EN1     LDA     #$00
        STA     PROIDX
        LDA     LTYPE        ;a pawn to the last rank?
        CMP     #$05
        BNE     EN5
        LDA     LT
        AND     #$70
        BNE     EN5
        LDX     #BK+8        ;any captured piece (or the spare
EN2     LDA     BOARD,X      ;queen)?
        CMP     #$CC
        BEQ     EN3
        DEX
        CPX     #BK+1
        BCS     EN2
        LDA     #STNOP-STTAB ;no: not possible
        STA     STATUS
        JMP     VTMAIN
EN3     LDA     #STPRO-STTAB ;ask for the piece
        STA     STATUS
        JSR     SHOWST
EN3A    JSR     VKEY
        LDX     #$03
EN3B    CMP     PROKEY,X
        BEQ     EN3C
        DEX
        BPL     EN3B
        BMI     EN3E
EN3C    LDA     PROFST,X     ;first index of this piece
        TAX
EN3D    LDA     BOARD,X      ;captured?
        CMP     #$CC
        BEQ     EN4
        INX
        TXA
        AND     #$01         ;two of each: Q (one spare) R B N
        BNE     EN3D
EN3E    LDA     #$07         ;not possible: BEL
        JSR     COUT
        JMP     EN3A
EN4     STX     PROIDX
EN5     LDA     #$00
        STA     STATUS
        STA     ENTN
        LDA     LF           ;the move for the engine: the en
        STA     PFROM        ;passant square and the game record
        LDA     LT
        STA     PTO
        JSR     DOMOVE       ;make the move
        LDA     LIDX
        STA     PIECE
        LDA     #$00         ;can Chessmate move?
        JMP     ENDCHK
;
;----------------------------------------------------------------------
; ENDCHK: can side A ($00 Chessmate, BK player) move? If not: mate
; or stalemate. Then Chessmate thinks, or the player
;----------------------------------------------------------------------
;
ENDCHK  STA     LSIDE
        JSR     MKTAB
        JSR     ANYMOV
        BCS     EC3
        JSR     KINCHK       ;no moves: in check?
        BCC     EC1
        LDA     #STLOS-STTAB ;the player is mated
        LDX     LSIDE
        BNE     EC2
        LDA     #STWIN-STTAB ;Chessmate is mated
        BNE     EC2
EC1     LDA     #STPAT-STTAB ;stalemate
EC2     JMP     GOVER
EC3     LDA     LSIDE
        BEQ     THINKQ
        JSR     KINCHK       ;the player is in check?
        BCC     EC4
        LDA     #STCHK-STTAB
        STA     STATUS
EC4     JMP     VTMAIN
;
;----------------------------------------------------------------------
; THINKQ: Chessmate makes its move. GO ends with JMP CHESS
;----------------------------------------------------------------------
;
THINKQ  LDA     #$00
        STA     FRESH
        JSR     MKTAB
        LDX     #$21         ;save the squares of the pieces
TQ1     LDA     BOARD,X
        STA     SNAP,X
        DEX
        BPL     TQ1
        JSR     SHOWB
        LDA     #$00
        STA     STATUS
        JSR     SHOWST
        JSR     SHOWP
        JSR     BUSY
        LDA     #$01
        STA     VMODE
        LDX     #STACK2      ;move stack
        STX     SP2
        JMP     GO
;
;----------------------------------------------------------------------
; CSTOK: may Chessmate castle, its king to square A? Carry set if it
; is legal (FIX, called from BESTMV)
;----------------------------------------------------------------------
;
CSTOK   STA     LT
        LDA     BOARD
        STA     LF
        LDA     #$00
        STA     LSIDE
        JSR     MKTAB
        JMP     LEGAL
;
;----------------------------------------------------------------------
; DOMOVE: make the player's move LF - LT with the Chessmate MOVE,
; castling and en passant as two moves, promotion: the spare queen or
; a captured piece comes back
;----------------------------------------------------------------------
;
DOMOVE  LDA     LIDX
        CMP     #BK          ;the king?
        BNE     DM1
        LDA     LT           ;the king two squares: castling
        SEC
        SBC     LF
        CMP     #$02
        BEQ     DMKS
        CMP     #$FE
        BNE     DM3
        LDA     LF           ;the rook from the corner to the square
        AND     #$70         ;the king passed
        STA     MVF
        LDA     LF
        SEC
        SBC     #$01
        BNE     DMCA         ;(JMP)
DMKS    LDA     LF
        ORA     #$07
        STA     MVF
        LDA     LF
        CLC
        ADC     #$01
DMCA    STA     MVT
        STA     PCASTL       ;the player has castled
        JSR     MOVPC        ;the king
        LDA     MVF
        STA     LF
        LDA     MVT
        STA     LT
        JMP     DM3          ;then the rook
DM1     LDA     EPV          ;en passant: first take the pawn
        BMI     DM3
        LDA     LT
        PHA
        LDA     EPV
        STA     LT
        JSR     MOVPC
        LDA     EPV
        STA     LF
        PLA
        STA     LT
DM3     JSR     MOVPC        ;the move
        LDX     PROIDX       ;promotion?
        BEQ     DM4
        LDA     LT           ;the piece to the square
        STA     BOARD,X
        LDA     #$01         ;a new piece: no castling with it
        STA     MOVED,X
        LDX     LIDX         ;the pawn off the board
        LDA     #$CC
        STA     BOARD,X
        JSR     MKTAB
DM4     LDA     #$FF
        STA     EPT
        LDX     LTYPE        ;remember the move for the panel
        LDA     PLET,X
        STA     LPP
        LDA     LTYPE+1
        STA     LPF
        LDA     LTYPE+2
        STA     LPT
        LDA     COLOUR       ;black moved: next move number
        BEQ     DM5
        INC     MOVNO
DM5     RTS
;
;  MOVPC: move the piece on LF to LT (capture what is there)
;
MOVPC   JSR     MKTAB
        LDX     LF
        LDA     SQTAB,X
        STA     PIECE
        TAX
        LDA     #$01         ;it has moved
        STA     MOVED,X
        LDA     LT
        STA     SQUARE
        LDA     #STACK2
        STA     SP2
        JSR     MOVE
        JMP     MKTAB
;
;----------------------------------------------------------------------
; MKTAB: the square table SQTAB, the piece (0-$21) on each square, $FF
; empty. Captured pieces ($CC, or $BB after REVERSE) are set to $CC
;----------------------------------------------------------------------
;
MKTAB   LDA     #$FF
        LDX     #$7F
MK1     STA     SQTAB,X
        DEX
        BPL     MK1
        LDX     #$21
MK2     LDA     BOARD,X
        TAY
        AND     #$88
        BEQ     MK3
        LDA     #$CC         ;captured
        STA     BOARD,X
        BNE     MK4
MK3     TXA
        STA     SQTAB,Y
MK4     DEX
        BPL     MK2
        RTS
;
;----------------------------------------------------------------------
; WHATMV: find the move Chessmate made, compare with SNAP. LCF = $FF:
; no move found
;----------------------------------------------------------------------
;
WHATMV  JSR     MKTAB
        LDA     #$FF
        STA     EPT
        STA     LCF
        LDX     #$10
WM1     LDA     BOARD,X      ;a piece of Chessmate that moved
        CMP     SNAP,X
        BEQ     WM3
        CMP     #$CC         ;a pawn that became a piece
        BEQ     WM3
        LDA     #$01
        STA     MOVED,X
        LDA     SNAP,X
        CMP     #$CC         ;a piece back: promotion
        BEQ     WM3
        STX     LCP
        STA     LCF
        LDA     BOARD,X
        STA     LCT
WM3     DEX
        BPL     WM1
        LDX     #$10         ;a promotion: from the pawn's square
WM4     LDA     SNAP,X
        CMP     #$CC
        BNE     WM5
        LDA     BOARD,X
        CMP     #$CC
        BEQ     WM5
        STA     LCT          ;the new piece
        LDA     #$01
        STA     MOVED,X
WM5     DEX
        BPL     WM4
        LDX     #$10
WM6     LDA     BOARD,X      ;the pawn went off the board
        CMP     #$CC
        BNE     WM7
        LDA     SNAP,X
        CMP     #$CC
        BEQ     WM7
        CPX     #$09
        BCC     WM7
        STA     LCF
        STX     LCP
WM7     DEX
        BPL     WM6
        LDA     LCF          ;nothing moved
        BMI     WM9
        LDX     LCP          ;a pawn two squares forward?
        LDA     PKIND,X
        STA     LCP
        CMP     #$05
        BNE     WM8
        LDA     LCT
        SEC
        SBC     LCF
        CMP     #$20
        BNE     WM8
        LDA     LCF          ;en passant square for the player
        CLC
        ADC     #$10
        STA     EPT
WM8     LDX     LCP          ;the piece letter
        LDA     PLET,X
        STA     LCP
        LDA     COLOUR       ;black moved: next move number
        BNE     WM9
        INC     MOVNO
WM9     RTS
;
;***********************************************************************
;
;       THE CHESSMATE ENGINE
;
;***********************************************************************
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
;  BKADD: BOOKPT to the next opening (+32)
;
BKADD   LDA     BOOKPT
        CLC
        ADC     #$20
        STA     BOOKPT
        BCC     BKADD1
        INC     BOOKPT+1
BKADD1  RTS
;
;***********************************************************************
;
;  GO: Chessmate's move. Play from the opening book or think.
;
;***********************************************************************
;
GOERR   JMP     ERROR
;
GO      JSR     SHOWB        ;show the player's move
        LDA     BOARD        ;a king is captured:
        BMI     GOERR        ;game over
        LDA     BK
        BMI     GOERR
        LDA     #$00         ;no en passant
        STA     EPSQ
        LDA     RNDCNT       ;random number
        STA     RANDOM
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
        BIT     SIDE         ;Chessmate white: no player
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
        LDA     #BOOK/256    ;opening 1
        STA     BOOKPT+1
        LDA     #BOOK&$FF
        STA     BOOKPT
        LDA     RANDOM       ;random opening 0-31
        AND     #$1F
        TAX
        BEQ     BKSRCH
GO5     JSR     BKADD        ;next opening
        DEX
        BNE     GO5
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
BKNXT   JSR     BKADD        ;next opening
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
BMVX    JMP     MAKEMV       ;(the branches got too long)
;
BMV4    LDA     LEDS         ;lose LED off
        AND     #$7F
        STA     LEDS
        LDA     BESTV
        CMP     #$82         ;value $82 or more:
        BPL     BMV5         ;no castling
        CMP     #$80
        BMI     BMVX
        LDA     CASTLE       ;king or board changed?
BMV5    BPL     BMVX
        LDA     CSQ1         ;squares 1 and 2 free?
        BMI     CST3
        LDA     CSQ2
        BMI     CST3
        LDA     BOARD        ;king on 3 (Chessmate white)?
        CMP     #$03
        BEQ     CST1
        LDA     CSQ3         ;black O-O-O, square 3 free?
        BMI     CST3
        LDA     #$02         ;FIX: is castling legal?
        JSR     CSTOK
        BCC     CST3
        LDA     CSQ3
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
CST1    LDA     #$01         ;FIX: is castling legal?
        JSR     CSTOK
        BCC     CST3
        LDA     #$03         ;white O-O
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
        LDA     #$05         ;FIX: is castling legal?
        JSR     CSTOK
        BCC     MAKEMV
        LDA     CSQ4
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
CST4    LDA     #$06         ;FIX: is castling legal?
        JSR     CSTOK
        BCC     MAKEMV
        LDA     #$05         ;black O-O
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
        BMI     CMREC
        LDA     BESTM        ;to rank 7?
        AND     #$70
        CMP     #$70
        BNE     CMREC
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
;
;  Record the move (VT100 version: the move is shown by the VT100
;  part, mate and stalemate are found there too)
;
CMREC   LDA     BESTVL       ;from square
        JSR     RECORD
        LDA     BESTM        ;to square
        JSR     RECORD
        JMP     CHESS        ;back to the VT100 part
;
;  RECORD: add square A to the game record in RSRAM. After 32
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
        INC     LEGALC       ;found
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
        JMP     SPINR        ;turn the spinner and RTS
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
;
;***********************************************************************
;
;       THE VT100 PART: MOVE CHECK, SCREEN, KEYBOARD
;
;***********************************************************************
;
;----------------------------------------------------------------------
; LEGAL: is the move LF - LT legal for side LSIDE ($00 Chessmate, BK
; player)? Carry set if it is. SQTAB must be up to date.
; Gives LIDX (piece), LTYPE (kind 0-5: K Q R B N P, then LF, LT), EPV
; (square of a pawn taken en passant, else FF)
;----------------------------------------------------------------------
;
LEGAL   LDA     #$FF
        STA     EPV
        LDA     LF
        ORA     LT
        AND     #$88
        BNE     LGNO
        LDX     LF
        LDA     SQTAB,X      ;the piece
        BMI     LGNO
        STA     LIDX
        JSR     SIDEA        ;of this side?
        CMP     LSIDE
        BNE     LGNO
        LDX     LIDX
        LDA     PKIND,X
        STA     LTYPE
        LDA     LF
        STA     LTYPE+1
        LDA     LT
        STA     LTYPE+2
        LDX     LT
        LDA     SQTAB,X      ;own piece on the to square?
        BMI     LG1
        JSR     SIDEA
        CMP     LSIDE
        BEQ     LGNO
LG1     LDA     LT
        SEC
        SBC     LF
        STA     LDIF
        LDX     LTYPE
        BEQ     LGK
        CPX     #$01
        BEQ     LGQ
        CPX     #$02
        BEQ     LGR
        CPX     #$03
        BEQ     LGB
        CPX     #$04
        BEQ     LGN
        JMP     LGP
LGNO    CLC
        RTS
;
LGQ     LDY     #$07         ;queen: 8 directions
        BNE     LGL
LGR     LDY     #$03         ;rook: 4 directions
        BNE     LGL
LGB     LDY     #$07         ;bishop: the diagonal ones
LGB1    JSR     LINEOK
        BCS     LGSAFE
        DEY
        CPY     #$03
        BNE     LGB1
        BEQ     LGNO
LGL     JSR     LINEOK
        BCS     LGSAFE
        DEY
        BPL     LGL
        BMI     LGNO
;
LGN     LDY     #$07         ;knight
LGN1    LDA     KNDIR,Y
        CMP     LDIF
        BEQ     LGSAFE
        DEY
        BPL     LGN1
        BMI     LGNO
;
LGK     LDY     #$07         ;king
LGK1    LDA     DIRS,Y
        CMP     LDIF
        BEQ     LGSAFE
        DEY
        BPL     LGK1
        LDA     LDIF         ;castling?
        CMP     #$02
        BEQ     LGK2
        CMP     #$FE
        BNE     LGNO
LGK2    JMP     CASTCK
;
LGSAFE  JMP     SAFE
LGNOP   CLC                  ;not legal
        RTS
;
LGP     LDA     #$10         ;pawn: forward is +$10 for Chessmate,
        LDX     LSIDE        ;-$10 for the player
        BEQ     LGP1
        LDA     #$F0
LGP1    STA     FWD
        LDX     LT
        CMP     LDIF         ;one square forward
        BNE     LGP2
        LDA     SQTAB,X
        BPL     LGNOP
        BMI     LGSAFE
LGP2    ASL     A            ;two squares forward
        CMP     LDIF
        BNE     LGP3
        LDA     SQTAB,X
        BPL     LGNOP
        LDA     LF           ;from the second rank
        CLC
        ADC     FWD
        TAX
        LDA     SQTAB,X
        BPL     LGNOP
        LDA     LF
        AND     #$70
        LDX     LSIDE
        BEQ     LGP2A
        CMP     #$60
        BEQ     LGSAFE
        BNE     LGNOP
LGP2A   CMP     #$10
        BEQ     LGSAFE
        BNE     LGNOP
LGP3    LDA     FWD          ;capture: forward and one to the side
        SEC
        SBC     #$01
        CMP     LDIF
        BEQ     LGP4
        CLC
        ADC     #$02
        CMP     LDIF
        BNE     LGNOP
LGP4    LDX     LT
        LDA     SQTAB,X
        BPL     LGSAFE       ;a piece of the other side
        LDA     LSIDE        ;en passant: only the player
        BEQ     LGNOP
        CPX     EPT
        BNE     LGNOP
        TXA                  ;the pawn is behind the to square
        SEC
        SBC     FWD
        STA     EPV
        JMP     SAFE
;
;  LINEOK: can the piece go from LF to LT in direction Y? Carry set if
;  it can (free way)
;
LINEOK  LDA     LF
LN1     CLC
        ADC     DIRS,Y
        TAX
        AND     #$88
        BNE     LN3
        CPX     LT
        BEQ     LN2
        LDA     SQTAB,X
        BPL     LN3          ;something in the way
        TXA
        JMP     LN1
LN2     SEC
        RTS
LN3     CLC
        RTS
;
;  CASTCK: castling, the king two squares on its first rank (for both
;  sides: Chessmate's first rank is rank 0, the player's rank 7)
;
CASTCK  LDX     LIDX         ;the king did not move
        LDA     MOVED,X
        BNE     CC9
        LDA     LF           ;on its own first rank
        AND     #$70
        LDX     LSIDE
        BEQ     CC0
        EOR     #$70
CC0     CMP     #$00
        BNE     CC9
        LDA     LDIF
        BMI     CC1
        LDA     LF           ;to the right: corner $x7
        ORA     #$07
        LDY     #$01
        BNE     CC2
CC1     LDA     LF           ;to the left: corner $x0
        AND     #$70
        LDY     #$FF
CC2     STA     CCRK
        STY     CCDIR
        TAX
        LDA     SQTAB,X      ;a rook of this side that did not move
        BMI     CC9
        TAX
        LDA     PKIND,X
        CMP     #$02
        BNE     CC9
        TXA
        JSR     SIDEA
        CMP     LSIDE
        BNE     CC9
        LDA     MOVED,X
        BNE     CC9
        LDA     LF           ;the squares between are empty
CC3     CLC
        ADC     CCDIR
        CMP     CCRK
        BEQ     CC4
        TAX
        LDA     SQTAB,X
        BPL     CC9
        TXA
        JMP     CC3
CC4     LDA     LF           ;the king is not in check and does not
        JSR     SQATT        ;pass a square that is attacked
        BCS     CC9
        LDA     LF
        CLC
        ADC     CCDIR
        JSR     SQATT
        BCS     CC9
        JMP     SAFE
CC9     CLC
        RTS
;
;  SAFE: make the move in SQTAB and look if the own king is attacked.
;  SQTAB is restored. Carry set: legal
;
SAFE    LDX     LF
        LDA     SQTAB,X
        STA     SV1
        LDX     LT
        LDA     SQTAB,X
        STA     SV2
        LDA     #$9F
        LDX     EPV
        BMI     SF1
        LDA     SQTAB,X
        STA     SV3
        LDA     #$9F
        STA     SQTAB,X
SF1     LDX     LF
        STA     SQTAB,X
        LDX     LT
        LDA     LIDX
        STA     SQTAB,X
        LDA     LTYPE        ;where is the king?
        BNE     SF2
        LDA     LT
        BPL     SF3
SF2     LDX     LSIDE        ;$00: BOARD, BK: BK
        LDA     BOARD,X
SF3     JSR     SQATT
        PHP
        LDX     LF           ;restore SQTAB
        LDA     SV1
        STA     SQTAB,X
        LDX     LT
        LDA     SV2
        STA     SQTAB,X
        LDX     EPV
        BMI     SF4
        LDA     SV3
        STA     SQTAB,X
SF4     PLP                  ;attacked: carry set, not legal
        BCS     SF5
        SEC
        RTS
SF5     CLC
        RTS
;
;  KINCHK: carry set if the king of LSIDE is in check
;
KINCHK  LDX     LSIDE
        LDA     BOARD,X
;
;  SQATT: carry set if square A is attacked by the other side of LSIDE
;
SQATT   STA     ATQ
        LDY     #$07         ;knights
AT1     LDA     ATQ
        CLC
        ADC     KNDIR,Y
        JSR     OPPAT        ;kind of the opponent's piece there
        CMP     #$04
        BEQ     ATYES
        DEY
        BPL     AT1
        LDY     #$07         ;king, and the first piece on the lines
AT2     LDA     ATQ
        CLC
        ADC     DIRS,Y
        JSR     OPPAT
        BEQ     ATYES        ;king
        LDA     ATQ
        STA     ATS
AT3     LDA     ATS          ;along the line
        CLC
        ADC     DIRS,Y
        STA     ATS
        TAX
        AND     #$88
        BNE     AT5
        LDA     SQTAB,X
        BMI     AT3          ;empty: go on
        TXA
        JSR     OPPAT
        BMI     AT5          ;own piece
        CMP     #$01         ;queen
        BEQ     ATYES
        CPY     #$04
        BCS     AT4
        CMP     #$02         ;rook on a straight line
        BEQ     ATYES
        BNE     AT5
AT4     CMP     #$03         ;bishop on a diagonal
        BEQ     ATYES
AT5     DEY
        BPL     AT2
        LDY     #$01         ;pawns: Chessmate's pawns attack from
        LDX     LSIDE        ;below, the player's from above
        BEQ     AT6
        LDY     #$03
AT6     LDA     ATQ
        SEC
        SBC     PWAT,Y
        JSR     OPPAT
        CMP     #$05
        BEQ     ATYES
        DEY
        TYA
        AND     #$01
        BEQ     AT6
        CLC
        RTS
ATYES   SEC
        RTS
;
;  OPPAT: A = kind (0-5) of the opponent's piece on square A, Z set
;  for the king. $FF (N set) for nothing, own piece or off the board.
;  Keeps Y
;
OPPAT   TAX
        AND     #$88
        BNE     OP1
        LDA     SQTAB,X
        BMI     OP1
        TAX
        JSR     SIDEA
        CMP     LSIDE
        BEQ     OP1
        LDA     PKIND,X
        RTS
OP1     LDA     #$FF
        RTS
;
;  SIDEA: the side of piece A: $00 Chessmate, BK player. Keeps X, Y
;
SIDEA   CMP     #BK
        LDA     #$00
        BCC     SDA1
        LDA     #BK
SDA1    RTS
;
;  ANYMOV: carry set if side LSIDE has a legal move
;
ANYMOV  LDA     #$10
        STA     AMI
AM1     LDA     AMI          ;each piece
        CLC
        ADC     LSIDE
        TAX
        LDA     BOARD,X
        CMP     #$CC
        BEQ     AM4
        STA     LF
        LDA     #$77         ;each square
        STA     LT
AM2     LDA     LT
        AND     #$88
        BNE     AM3
        JSR     LEGAL
        BCS     AM5
AM3     DEC     LT
        BPL     AM2
AM4     DEC     AMI
        BPL     AM1
        CLC
AM5     RTS
;----------------------------------------------------------------------
; Squares: real square = rank*8+file (a1 = 0), internal square = $RF
; with Chessmate's own pieces on rank 0
;----------------------------------------------------------------------
;
;  TYPSQ: the square typed at ENTBUF+X, internal
;
TYPSQ   LDA     ENTBUF+1,X   ;rank
        SEC
        SBC     #'1'
        ASL     A
        ASL     A
        ASL     A
        STA     TMP
        LDA     ENTBUF,X     ;file
        SEC
        SBC     #'A'
        ORA     TMP
;
;  RTOI: real square A to internal
;
RTOI    STA     TMP
        AND     #$07
        LDX     COLOUR
        BEQ     RI1
        EOR     #$07         ;Chessmate white: files reversed
        STA     TMP2
        LDA     TMP
        AND     #$38
        ASL     A
        ORA     TMP2
        RTS
RI1     STA     TMP2         ;Chessmate black: ranks reversed
        LDA     TMP
        AND     #$38
        EOR     #$38
        ASL     A
        ORA     TMP2
        RTS
;
;  ITOR: internal square A to real
;
ITOR    STA     TMP
        AND     #$07
        LDX     COLOUR
        BEQ     IR1
        EOR     #$07
        STA     TMP2
        LDA     TMP
        LSR     A
        AND     #$38
        ORA     TMP2
        RTS
IR1     STA     TMP2
        LDA     TMP
        LSR     A
        AND     #$38
        EOR     #$38
        ORA     TMP2
        RTS
;
;
;----------------------------------------------------------------------
; THE SCREEN
;
;      a    b    c    d    e    f    g    h      Commodore Chessmate 1978
;  8   BR   BN   BB   BQ   BK   BB   BN   BR  8  Microchess 1.5, P. Jennings
;  ..                                            KIM-1 VT100 version 2
;  1   WR   WN   WB   WQ   WK   WB   WN   WR  1  You   : White
;      a    b    c    d    e    f    g    h      Level : 4
;                                                You   : Pawn   e2-e4
; Dark squares in reverse video (solid), the     I move: Pawn   e7-e5
; pieces as colour and letter (WP, BK), the      Move  : 2
; player's side at the bottom                    Key   > _
;                                                status, help lines
;----------------------------------------------------------------------
;
;  SCRINI: clear the screen and draw everything that does not change
;
SCRINI  LDX     #SCLS-STRS
        JSR     PUTS
        JSR     PRTXT
        LDY     #$00         ;the second line of the squares
SI1     TYA
        ASL     A
        ADC     #BROW+1
        STA     CURY
        LDA     #BCOL
        STA     CURX
        JSR     GOTO
        LDA     #$00
        STA     IDX
SI2     TYA                  ;dark: row + column odd
        EOR     IDX
        AND     #$01
        STA     SQ
        BEQ     SI3
        LDX     #SREV-STRS   ;dark: reverse video
        JSR     PUTS
SI3     LDX     #$05
SI4     JSR     SPACE
        DEX
        BNE     SI4
        LDA     SQ
        BEQ     SI5
        LDX     #SNORM-STRS
        JSR     PUTS
SI5     INC     IDX
        LDA     IDX
        CMP     #$08
        BNE     SI2
        INY
        CPY     #$08
        BNE     SI1
        LDA     #$FF         ;all squares must be drawn
        LDX     #$3F
SI6     STA     SHADOW,X
        DEX
        BPL     SI6
        JMP     LABELS
;
;  SHOWB: draw the squares that changed
;
SHOWB   JSR     MKTAB
        LDY     #$3F
SB1     STY     IDX          ;screen square to real square
        TYA
        LDX     COLOUR
        BEQ     SB2
        EOR     #$07         ;player black: h1 top left
        JMP     SB3
SB2     EOR     #$38         ;player white: a8 top left
SB3     JSR     RTOI
        TAX
        LDA     SQTAB,X
        BMI     SB4
        TAX                  ;piece letter and colour
        LDY     PKIND,X
        JSR     SIDEA        ;white: a piece of Chessmate when it
        BEQ     SB3A         ;plays white, of the player when it
        LDA     #$FF         ;plays black
SB3A    EOR     COLOUR
        AND     #$80         ;bit 7: white
        ORA     PLET,Y
        BNE     SB5
SB4     LDA     #$00
SB5     LDY     IDX
        CMP     SHADOW,Y
        BEQ     SB6
        STA     SHADOW,Y
        STA     PIECE2
        JSR     DRAWSQ
        LDY     IDX
SB6     DEY
        BPL     SB1
        RTS
;
;  DRAWSQ: draw the first line of screen square IDX with PIECE2
;
DRAWSQ  LDA     IDX          ;row = BROW + 2 * row of squares
        LSR     A
        LSR     A
        LSR     A
        STA     SQ
        ASL     A
        ADC     #BROW
        STA     CURY
        LDA     IDX          ;column = BCOL + 5 * column
        AND     #$07
        STA     CURX
        ASL     A
        ASL     A
        ADC     CURX
        ADC     #BCOL
        STA     CURX
        JSR     GOTO
        LDA     IDX          ;dark: row + column odd
        EOR     SQ
        AND     #$01
        STA     TMP
        BEQ     DS0
        LDX     #SREV-STRS   ;dark: reverse video
        JSR     PUTS
DS0     JSR     SPACE
        JSR     SPACE
        LDA     PIECE2       ;empty?
        BEQ     DS4
        LDA     #'B'         ;colour: W or B
        BIT     PIECE2
        BPL     DS1
        LDA     #'W'
DS1     JSR     COUT
        LDA     PIECE2       ;piece letter
        AND     #$7F
        JSR     COUT
        JMP     DS5
DS4     JSR     SPACE
        JSR     SPACE
DS5     JSR     SPACE
        LDA     TMP          ;back to normal video
        BEQ     DS6
        LDX     #SNORM-STRS
        JMP     PUTS
DS6     RTS
;
;  LABELS: file letters and rank digits, the colour of the player
;
LABELS  LDA     #BROW-1
        JSR     LB1
        LDA     #BROW+16
        JSR     LB1
        LDA     #BCOL-2
        JSR     LB4
        LDA     #BCOL+41
        JSR     LB4
        LDA     #ROWYOU
        JSR     VALPOS
        LDX     #$00
        LDA     COLOUR
        BEQ     LB0
        LDX     #$05
LB0     LDY     #$05
LB01    LDA     COLTXT,X
        JSR     COUT
        INX
        DEY
        BNE     LB01
        RTS
LB1     STA     CURY
        LDA     #BCOL+2
        STA     CURX
        LDY     #$00
LB2     JSR     GOTO
        TYA
        LDX     COLOUR
        BEQ     LB3
        EOR     #$07
LB3     CLC
        ADC     #'a'
        JSR     COUT
        LDA     CURX
        CLC
        ADC     #$05
        STA     CURX
        INY
        CPY     #$08
        BNE     LB2
        RTS
LB4     STA     CURX
        LDA     #BROW
        STA     CURY
        LDY     #$00
LB5     JSR     GOTO
        TYA
        LDX     COLOUR
        BNE     LB6
        EOR     #$07
LB6     CLC
        ADC     #'1'
        JSR     COUT
        INC     CURY
        INC     CURY
        INY
        CPY     #$08
        BNE     LB5
        RTS
;
;
;  SHOWP: the panel
;
SHOWP   LDA     #ROWYOU+1    ;level
        JSR     VALPOS
        LDA     VLEV
        CLC
        ADC     #'1'
        JSR     COUT
        LDA     #ROWLAS      ;the player's last move
        JSR     VALPOS
        LDY     LPP
        LDA     LPF
        LDX     LPT
        JSR     SHOWMV
        LDA     #ROWLAS+1    ;the move of Chessmate
        JSR     VALPOS
        LDY     LCP
        LDA     LCF
        LDX     LCT
        JSR     SHOWMV
        LDA     #ROWMOV      ;move number
        JSR     VALPOS
        LDA     MOVNO
        JSR     DEC3
        JSR     SPACE
;
;  SHOWST: the status text
;
SHOWST  LDA     #PCOL
        STA     CURX
        LDA     #ROWST
        STA     CURY
        JSR     GOTO
        LDX     STATUS
        LDY     #26          ;26 long
SST1    LDA     STTAB,X
        BEQ     SST2
        INX
        BNE     SST3
SST2    LDA     #' '
SST3    JSR     COUT
        DEY
        BNE     SST1
        RTS
;
;  SHOWMV: show move A - X (internal squares) of piece Y, e.g.
;  "Knight g1-f3". A = FF: no move
;
SHOWMV  STA     MVF
        STX     MVT
        TAX
        BMI     SM3
        TYA                  ;piece name, 6 long
        AND     #$7F
        LDX     #$06
SM1     CMP     PNAMES,X
        BEQ     SM2
        DEX
        BNE     SM1
SM2     TXA
        ASL     A
        STA     TMP
        ASL     A
        ADC     TMP
        TAX
        LDY     #$06
SM2A    LDA     PNAME,X
        JSR     COUT
        INX
        DEY
        BNE     SM2A
        JSR     SPACE
        LDA     MVF
        JSR     SQOUT
        LDA     #'-'
        JSR     COUT
        LDA     MVT
        JSR     SQOUT
        JMP     SPACE
SM3     LDY     #13          ;no move: spaces
SM4     JSR     SPACE
        DEY
        BNE     SM4
        RTS
;
;  SQOUT: print internal square A, e.g. "e4"
;
SQOUT   JSR     ITOR
        PHA
        AND     #$07
        CLC
        ADC     #'a'
        JSR     COUT
        PLA
        LSR     A
        LSR     A
        LSR     A
        CLC
        ADC     #'1'
        JMP     COUT
;
;  UPMOVE: show the move being typed at "You"
;
UPMOVE  LDA     ENTN
        BNE     UM0
        LDA     TYPED        ;all keys gone: the last move again
        BEQ     UM4
        LDA     #$00
        STA     TYPED
        LDA     #ROWLAS
        JSR     VALPOS
        LDY     LPP
        LDA     LPF
        LDX     LPT
        JMP     SHOWMV
UM0     STA     TYPED
        LDA     #ROWLAS
        JSR     VALPOS
        LDX     #13
UM1     JSR     SPACE
        DEX
        BNE     UM1
        LDA     #ROWLAS
        JSR     VALPOS
        LDY     #$00
UM2     CPY     ENTN
        BEQ     UM4
        LDA     ENTBUF,Y
        ORA     #$20         ;lower case
        JSR     COUT
        CPY     #$01
        BNE     UM3
        LDA     #'-'
        JSR     COUT
UM3     INY
        BNE     UM2
UM4     RTS
;
;  VALPOS: cursor to the value in row A of the panel, keeps X and Y
;
VALPOS   STA     CURY
        LDA     #VALX
        STA     CURX
        JMP     GOTO
;
;  BUSY: Chessmate thinks: no cursor, a dash at the key prompt
;
BUSY    LDX     #SCUROF-STRS
        JSR     PUTS
        LDA     #ROWKEY
        JSR     VALPOS
        LDA     #'-'
        JMP     COUT
;
;
;  VKEY: wait for a key at the key prompt (the KIM-1 echoes it),
;  lower case to upper case
;
VKEY   LDA     #ROWKEY
        JSR     VALPOS
        JSR     SPACE
        JSR     GOTO
        LDX     #SCURON-STRS
        JSR     PUTS
        JSR     GETCH
        AND     #$7F
        PHA                  ;add it to the random number
        CLC
        ADC     RNDCNT
        STA     RNDCNT
        PLA
        CMP     #'a'
        BCC     KI1
        AND     #$DF
KI1     RTS
;
;  GOTO: cursor to CURX, CURY: ESC [ row ; col H. Keeps X and Y
;
GOTO    STX     SAVX
        LDA     #$1B
        JSR     COUT
        LDA     #'['
        JSR     COUT
        LDA     CURY
        JSR     DECOUT
        LDA     #$3B         ;";"
        JSR     COUT
        LDA     CURX
        JSR     DECOUT
        LDA     #'H'
        JSR     COUT
        LDX     SAVX
        RTS
;
;  DECOUT: print A (0-99) in decimal, changes X
;
DECOUT  LDX     #$2F
        SEC
DEC1    INX
        SBC     #10
        BCS     DEC1
        ADC     #$3A
        PHA
        TXA
        CMP     #'0'
        BEQ     DEC2
        JSR     COUT
DEC2    PLA
;
;  COUT: print A with OUTCH, keeps A, X and Y
;
COUT    PHA
        INC     RNDCNT       ;random number for the opening book
        STX     IOX
        STY     IOY
        JSR     OUTCH
        LDX     IOX
        LDY     IOY
        PLA
        RTS
;
SPACE   LDA     #' '
        JMP     COUT
;
;  PUTS: print the string at STRS+X up to $00, changes X
;
PUTS    LDA     STRS,X
        BEQ     PUTS1
        JSR     COUT
        INX
        BNE     PUTS
PUTS1   RTS
;
;  PRTXT: print the texts: column, row, text, $00 ... $FF
;
PRTXT   LDA     #TEXTS&$FF
        STA     VPTR
        LDA     #TEXTS/256
        STA     VPTR+1
        LDY     #$00
PT1     LDA     (VPTR),Y
        BMI     PT4
        STA     CURX
        JSR     INCPTR
        LDA     (VPTR),Y
        STA     CURY
        JSR     INCPTR
        JSR     GOTO
PT2     LDA     (VPTR),Y
        BEQ     PT3
        JSR     COUT
        JSR     INCPTR
        JMP     PT2
PT3     JSR     INCPTR
        JMP     PT1
PT4     RTS
INCPTR  INC     VPTR
        BNE     INCP1
        INC     VPTR+1
INCP1   RTS
;
;  DEC3: print A (0-199) in decimal, changes X
;
DEC3    CMP     #100
        BCC     DECOUT
        SBC     #100
        PHA
        LDA     #'1'
        JSR     COUT
        PLA
        LDX     #$2F         ;two digits, also a leading 0
        SEC
DEC3A   INX
        SBC     #10
        BCS     DEC3A
        ADC     #$3A
        PHA
        TXA
        JSR     COUT
        PLA
        JMP     COUT
;
;
;  SPINR: Chessmate is thinking, turn the spinner at the key prompt
;  (called by the engine for every move evaluated), keeps X and Y
;
SPINR   INC     SPIN
        LDA     SPIN
        AND     #$07         ;every 8th time
        BNE     SPR1
        TXA
        PHA
        LDA     #ROWKEY
        JSR     VALPOS
        LDA     SPIN         ;next spinner character
        LSR     A
        LSR     A
        LSR     A
        AND     #$03
        TAX
        LDA     SPINCH,X
        JSR     COUT
        PLA
        TAX
SPR1    RTS
;----------------------------------------------------------------------
; TABLES
;----------------------------------------------------------------------
;
DIRS    .BYTE   $01,$FF,$10,$F0,$11,$EF,$0F,$F1 ;straight, diagonal
KNDIR   .BYTE   $21,$1F,$12,$0E,$DF,$E1,$EE,$F2 ;knight
PWAT    .BYTE   $F1,$EF,$0F,$11 ;where an attacking pawn stands
PROKEY  .TEXT   "QRBN"
PROFST  .BYTE   $12,$14,$16,$18 ;first index of Q R B N (player)
;
;  PKIND: piece index $00-$21 to kind 0-5 (K Q R B N P)
;
PKIND   .BYTE   0,1,1,2,2,3,3,4,4,5,5,5,5,5,5,5,5
        .BYTE   0,1,1,2,2,3,3,4,4,5,5,5,5,5,5,5,5
PLET    .TEXT   "KQRBNP"
PNAMES  .TEXT   " KQRBNP"
PNAME   .TEXT   "      "
        .TEXT   "King  "
        .TEXT   "Queen "
        .TEXT   "Rook  "
        .TEXT   "Bishop"
        .TEXT   "Knight"
        .TEXT   "Pawn  "
COLTXT  .TEXT   "WhiteBlack"
SPINCH  .BYTE   $7C,$2F,$2D,$5C
;
;  status texts
;
STTAB   .BYTE   0
STCHK   .TEXT   "Check"
        .BYTE   0
STLOS   .TEXT   "Checkmate, Chessmate wins"
        .BYTE   0
STWIN   .TEXT   "Checkmate, you win"
        .BYTE   0
STPAT   .TEXT   "Stalemate, a draw"
        .BYTE   0
STRES   .TEXT   "I resign, you win"
        .BYTE   0
STILL   .TEXT   "Move not possible"
        .BYTE   0
STPRO   .TEXT   "Promote to Q, R, B or N"
        .BYTE   0
STNOP   .TEXT   "No piece to promote to"
        .BYTE   0
;
;  VT100 sequences
;
STRS
SCLS    .BYTE   $1B
        .TEXT   "[0m"
        .BYTE   $1B
        .TEXT   "[2J"
        .BYTE   0
SREV    .BYTE   $1B
        .TEXT   "[7m"
        .BYTE   0
SNORM   .BYTE   $1B
        .TEXT   "[0m"
        .BYTE   0
SCUROF  .BYTE   $1B
        .TEXT   "[?25l"
        .BYTE   0
SCURON  .BYTE   $1B
        .TEXT   "[?25h"
        .BYTE   0
;
;  screen texts: column, row, text, $00 ... $FF
;
TEXTS   .BYTE   PCOL,2
        .TEXT   "Commodore Chessmate 1978"
        .BYTE   0
        .BYTE   PCOL,3
        .TEXT   "Microchess 1.5, P. Jennings"
        .BYTE   0
        .BYTE   PCOL,4
        .TEXT   "KIM-1 VT100 version 2"
        .BYTE   0
        .BYTE   PCOL,ROWYOU+1
        .TEXT   "Level :"
        .BYTE   0
        .BYTE   PCOL,ROWYOU
        .TEXT   "You   :"
        .BYTE   0
        .BYTE   PCOL,ROWLAS
        .TEXT   "You   :"
        .BYTE   0
        .BYTE   PCOL,ROWLAS+1
        .TEXT   "I move:"
        .BYTE   0
        .BYTE   PCOL,ROWMOV
        .TEXT   "Move  :"
        .BYTE   0
        .BYTE   PCOL,ROWKEY
        .TEXT   "Key   >"
        .BYTE   0
        .BYTE   PCOL,18
        .TEXT   "e2e4 RET  your move"
        .BYTE   0
        .BYTE   PCOL,19
        .TEXT   "BS        back one key"
        .BYTE   0
        .BYTE   PCOL,20
        .TEXT   "N         new game"
        .BYTE   0
        .BYTE   PCOL,21
        .TEXT   "S         swap sides"
        .BYTE   0
        .BYTE   PCOL,22
        .TEXT   "L         level 1-8"
        .BYTE   0
        .BYTE   PCOL,23
        .TEXT   "R redraw  Q quit"
        .BYTE   0
        .BYTE   $FF
;
; MicroChess: initial positions
;
;
;***********************************************************************
;
;  OPENING BOOK (from OPENBOOK.ASM, the 1K ROM of the 6530-024)
;
; Format: 32 entries of 32 bytes, 16 half moves of 2 bytes (FROM, TO).
; Even half moves are White, odd half moves are Black. Each square is
; one byte $RF: R = rank, F = file, both 0-7, seen from the side that
; makes the move:
;   R = 0 is the own back rank (White: rank 1, Black: rank 8)
;   F = 0 is the file on the right hand of the mover
;       (White: h-file, Black: a-file)
; So White squares are $RF -> file "hgfedcba"[F], rank R+1 and Black
; squares are ($RF EOR $77) decoded the same way. This is the same
; coordinate system the main ROM uses internally (board seen from the
; side to move), which is why the moves can be compared directly with
; the game record in RSRAM.
;
; Decoding of the format by Michael Gardi.
;
; The addresses in the headers are those of the Chessmate ($8C00).
;
;***********************************************************************
;
;-----------------------------------------------------------------------
; Opening  1  $8C00  Four Knights' game
;             manual: "4 Knights' game"  (Spanish four knights, symmetrical)
;-----------------------------------------------------------------------
BOOK    .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $06,$25,$06,$25  ; 3. b1-c3  g8-f6
        .BYTE   $02,$46,$05,$41  ; 4. f1-b5  f8-b4
        .BYTE   $03,$01,$04,$06  ; 5. e1-g1  e8-g8
        .BYTE   $14,$24,$13,$23  ; 6. d2-d3  d7-d6
        .BYTE   $05,$41,$41,$52  ; 7. c1-g5  b4-c3
        .BYTE   $16,$25,$03,$14  ; 8. b2-c3  d8-e7
;
;-----------------------------------------------------------------------
; Opening  2  $8C20  Queen's gambit accepted
;             manual: "Accepted lady's gambit"
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$13,$33  ; 1. d2-d4  d7-d5
        .BYTE   $15,$35,$33,$42  ; 2. c2-c4  d5-c4
        .BYTE   $01,$22,$06,$25  ; 3. g1-f3  g8-f6
        .BYTE   $13,$23,$14,$24  ; 4. e2-e3  e7-e6
        .BYTE   $02,$35,$12,$32  ; 5. f1-c4  c7-c5
        .BYTE   $03,$01,$10,$20  ; 6. e1-g1  a7-a6
        .BYTE   $04,$13,$01,$22  ; 7. d1-e2  b8-c6
        .BYTE   $06,$25,$32,$43  ; 8. b1-c3  c5-d4
;
;-----------------------------------------------------------------------
; Opening  3  $8C40  Bird's opening
;             manual: "Birds opening"
;-----------------------------------------------------------------------
        .BYTE   $12,$32,$13,$33  ; 1. f2-f4  d7-d5
        .BYTE   $13,$23,$06,$25  ; 2. e2-e3  g8-f6
        .BYTE   $01,$22,$12,$32  ; 3. g1-f3  c7-c5
        .BYTE   $16,$26,$14,$24  ; 4. b2-b3  e7-e6
        .BYTE   $05,$16,$01,$22  ; 5. c1-b2  b8-c6
        .BYTE   $02,$46,$02,$13  ; 6. f1-b5  c8-d7
        .BYTE   $03,$01,$05,$23  ; 7. e1-g1  f8-d6
        .BYTE   $14,$24,$03,$12  ; 8. d2-d3  d8-c7
;
;-----------------------------------------------------------------------
; Opening  4  $8C60  Bishop's opening
;             manual: "Bishops' game"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $02,$35,$06,$25  ; 2. f1-c4  g8-f6
        .BYTE   $14,$34,$34,$43  ; 3. d2-d4  e5-d4
        .BYTE   $01,$22,$25,$44  ; 4. g1-f3  f6-e4
        .BYTE   $04,$34,$44,$25  ; 5. d1-d4  e4-f6
        .BYTE   $05,$41,$05,$14  ; 6. c1-g5  f8-e7
        .BYTE   $06,$25,$12,$22  ; 7. b1-c3  c7-c6
        .BYTE   $03,$05,$13,$33  ; 8. e1-c1  d7-d5
;
;-----------------------------------------------------------------------
; Opening  5  $8C80  Sicilian defence
;             manual: "Sicilian"  (open Sicilian, dragon set-up)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$12,$32  ; 1. e2-e4  c7-c5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $14,$34,$32,$43  ; 3. d2-d4  c5-d4
        .BYTE   $22,$34,$06,$25  ; 4. f3-d4  g8-f6
        .BYTE   $06,$25,$13,$23  ; 5. b1-c3  d7-d6
        .BYTE   $02,$13,$16,$26  ; 6. f1-e2  g7-g6
        .BYTE   $05,$23,$05,$16  ; 7. c1-e3  f8-g7
        .BYTE   $03,$01,$04,$06  ; 8. e1-g1  e8-g8
;
;-----------------------------------------------------------------------
; Opening  6  $8CA0  Closed Sicilian
;             manual: "Closed Sicilian"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$12,$32  ; 1. e2-e4  c7-c5
        .BYTE   $06,$25,$01,$22  ; 2. b1-c3  b8-c6
        .BYTE   $11,$21,$16,$26  ; 3. g2-g3  g7-g6
        .BYTE   $02,$11,$05,$16  ; 4. f1-g2  f8-g7
        .BYTE   $14,$24,$14,$24  ; 5. d2-d3  e7-e6
        .BYTE   $05,$23,$13,$23  ; 6. c1-e3  d7-d6
        .BYTE   $01,$13,$22,$43  ; 7. g1-e2  c6-d4
        .BYTE   $03,$01,$06,$14  ; 8. e1-g1  g8-e7
;
;-----------------------------------------------------------------------
; Opening  7  $8CC0  Giuoco piano
;             manual: "Giuoco Piano"  (c3/d4 main line)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$35,$05,$32  ; 3. f1-c4  f8-c5
        .BYTE   $15,$25,$06,$25  ; 4. c2-c3  g8-f6
        .BYTE   $14,$34,$34,$43  ; 5. d2-d4  e5-d4
        .BYTE   $25,$34,$32,$41  ; 6. c3-d4  c5-b4
        .BYTE   $06,$25,$25,$44  ; 7. b1-c3  f6-e4
        .BYTE   $03,$01,$44,$52  ; 8. e1-g1  e4-c3
;
;-----------------------------------------------------------------------
; Opening  8  $8CE0  Reti opening
;             manual: "Reti system"  (transposes to a symmetrical English)
;-----------------------------------------------------------------------
        .BYTE   $01,$22,$06,$25  ; 1. g1-f3  g8-f6
        .BYTE   $15,$35,$12,$32  ; 2. c2-c4  c7-c5
        .BYTE   $14,$34,$32,$43  ; 3. d2-d4  c5-d4
        .BYTE   $22,$34,$14,$24  ; 4. f3-d4  e7-e6
        .BYTE   $06,$25,$05,$41  ; 5. b1-c3  f8-b4
        .BYTE   $05,$14,$04,$06  ; 6. c1-d2  e8-g8
        .BYTE   $13,$23,$01,$22  ; 7. e2-e3  b8-c6
        .BYTE   $02,$13,$13,$33  ; 8. f1-e2  d7-d5
;
;-----------------------------------------------------------------------
; Opening  9  $8D00  Petroff defence
;             manual: "Russian defence"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$06,$25  ; 2. g1-f3  g8-f6
        .BYTE   $22,$43,$13,$23  ; 3. f3-e5  d7-d6
        .BYTE   $43,$22,$25,$44  ; 4. e5-f3  f6-e4
        .BYTE   $14,$34,$23,$33  ; 5. d2-d4  d6-d5
        .BYTE   $02,$24,$05,$23  ; 6. f1-d3  f8-d6
        .BYTE   $03,$01,$04,$06  ; 7. e1-g1  e8-g8
        .BYTE   $15,$35,$12,$22  ; 8. c2-c4  c7-c6
;
;-----------------------------------------------------------------------
; Opening 10  $8D20  Catalan opening
;             manual: "Catalonian opening"  (open Catalan, Qa4+)
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$06,$25  ; 1. d2-d4  g8-f6
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $11,$21,$13,$33  ; 3. g2-g3  d7-d5
        .BYTE   $02,$11,$33,$42  ; 4. f1-g2  d5-c4
        .BYTE   $04,$37,$01,$13  ; 5. d1-a4  b8-d7
        .BYTE   $37,$35,$10,$20  ; 6. a4-c4  a7-a6
        .BYTE   $01,$22,$11,$31  ; 7. g1-f3  b7-b5
        .BYTE   $35,$55,$00,$10  ; 8. c4-c6  a8-a7
;
;-----------------------------------------------------------------------
; Opening 11  $8D40  Alekhine's defence
;             manual: "Aljechin defence"  (four pawns attack)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$06,$25  ; 1. e2-e4  g8-f6
        .BYTE   $33,$43,$25,$33  ; 2. e4-e5  f6-d5
        .BYTE   $14,$34,$13,$23  ; 3. d2-d4  d7-d6
        .BYTE   $15,$35,$33,$21  ; 4. c2-c4  d5-b6
        .BYTE   $12,$32,$23,$34  ; 5. f2-f4  d6-e5
        .BYTE   $32,$43,$01,$22  ; 6. f4-e5  b8-c6
        .BYTE   $05,$23,$02,$35  ; 7. c1-e3  c8-f5
        .BYTE   $06,$25,$14,$24  ; 8. b1-c3  e7-e6
;
;-----------------------------------------------------------------------
; Opening 12  $8D60  Dutch defence
;             manual: "Dutch"  (stonewall set-up)
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$15,$35  ; 1. d2-d4  f7-f5
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $01,$22,$06,$25  ; 3. g1-f3  g8-f6
        .BYTE   $11,$21,$05,$14  ; 4. g2-g3  f8-e7
        .BYTE   $02,$11,$04,$06  ; 5. f1-g2  e8-g8
        .BYTE   $03,$01,$13,$33  ; 6. e1-g1  d7-d5
        .BYTE   $06,$25,$12,$22  ; 7. b1-c3  c7-c6
        .BYTE   $05,$32,$03,$04  ; 8. c1-f4  d8-e8
;
;-----------------------------------------------------------------------
; Opening 13  $8D80  Two knights' defence
;             manual: "2 Knights' defence"  (via the Scotch gambit)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$35,$06,$25  ; 3. f1-c4  g8-f6
        .BYTE   $14,$34,$34,$43  ; 4. d2-d4  e5-d4
        .BYTE   $03,$01,$25,$44  ; 5. e1-g1  f6-e4
        .BYTE   $02,$03,$13,$33  ; 6. f1-e1  d7-d5
        .BYTE   $35,$44,$03,$33  ; 7. c4-d5  d8-d5
        .BYTE   $06,$25,$33,$30  ; 8. b1-c3  d5-a5
;
;-----------------------------------------------------------------------
; Opening 14  $8DA0  Nimzo-Indian defence
;             manual: "Nimzo-Indian defence"  (classical, 4.Qc2)
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$06,$25  ; 1. d2-d4  g8-f6
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $06,$25,$05,$41  ; 3. b1-c3  f8-b4
        .BYTE   $04,$15,$01,$22  ; 4. d1-c2  b8-c6
        .BYTE   $01,$22,$13,$23  ; 5. g1-f3  d7-d6
        .BYTE   $05,$14,$24,$34  ; 6. c1-d2  e6-e5
        .BYTE   $17,$27,$41,$52  ; 7. a2-a3  b4-c3
        .BYTE   $14,$25,$03,$14  ; 8. d2-c3  d8-e7
;
;-----------------------------------------------------------------------
; Opening 15  $8DC0  Nimzowitsch defence
;             manual: "Nimzowitsch defence"  (1.e4 Nc6)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$01,$22  ; 1. e2-e4  b8-c6
        .BYTE   $14,$34,$13,$33  ; 2. d2-d4  d7-d5
        .BYTE   $33,$44,$03,$33  ; 3. e4-d5  d8-d5
        .BYTE   $01,$22,$14,$34  ; 4. g1-f3  e7-e5
        .BYTE   $06,$25,$05,$41  ; 5. b1-c3  f8-b4
        .BYTE   $05,$23,$02,$46  ; 6. c1-e3  c8-g4
        .BYTE   $02,$13,$04,$02  ; 7. f1-e2  e8-c8
        .BYTE   $03,$01,$33,$30  ; 8. e1-g1  d5-a5
;
;-----------------------------------------------------------------------
; Opening 16  $8DE0  Queen's gambit declined
;             manual: "Manhattan variation"  (Manhattan variation)
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$13,$33  ; 1. d2-d4  d7-d5
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $06,$25,$06,$25  ; 3. b1-c3  g8-f6
        .BYTE   $05,$41,$01,$13  ; 4. c1-g5  b8-d7
        .BYTE   $01,$22,$05,$41  ; 5. g1-f3  f8-b4
        .BYTE   $35,$44,$24,$33  ; 6. c4-d5  e6-d5
        .BYTE   $13,$23,$12,$32  ; 7. e2-e3  c7-c5
        .BYTE   $02,$24,$03,$30  ; 8. f1-d3  d8-a5
;
;-----------------------------------------------------------------------
; Opening 17  $8E00  Slav defence
;             manual: "Slavic defence"
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$13,$33  ; 1. d2-d4  d7-d5
        .BYTE   $15,$35,$12,$22  ; 2. c2-c4  c7-c6
        .BYTE   $01,$22,$06,$25  ; 3. g1-f3  g8-f6
        .BYTE   $06,$25,$33,$42  ; 4. b1-c3  d5-c4
        .BYTE   $17,$37,$02,$35  ; 5. a2-a4  c8-f5
        .BYTE   $22,$43,$01,$13  ; 6. f3-e5  b8-d7
        .BYTE   $43,$35,$03,$12  ; 7. e5-c4  d8-c7
        .BYTE   $11,$21,$14,$34  ; 8. g2-g3  e7-e5
;
;-----------------------------------------------------------------------
; Opening 18  $8E20  Ruy Lopez, Steinitz defence
;             manual: "Spanish Party (Steinitz defence)"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$46,$13,$23  ; 3. f1-b5  d7-d6
        .BYTE   $14,$34,$02,$13  ; 4. d2-d4  c8-d7
        .BYTE   $06,$25,$06,$25  ; 5. b1-c3  g8-f6
        .BYTE   $03,$01,$05,$14  ; 6. e1-g1  f8-e7
        .BYTE   $02,$03,$34,$43  ; 7. f1-e1  e5-d4
        .BYTE   $22,$34,$04,$06  ; 8. f3-d4  e8-g8
;
;-----------------------------------------------------------------------
; Opening 19  $8E40  Tarrasch defence
;             manual: "Tarrasch defence"
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$13,$33  ; 1. d2-d4  d7-d5
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $06,$25,$12,$32  ; 3. b1-c3  c7-c5
        .BYTE   $35,$44,$24,$33  ; 4. c4-d5  e6-d5
        .BYTE   $01,$22,$01,$22  ; 5. g1-f3  b8-c6
        .BYTE   $11,$21,$06,$25  ; 6. g2-g3  g8-f6
        .BYTE   $02,$11,$32,$43  ; 7. f1-g2  c5-d4
        .BYTE   $22,$34,$05,$32  ; 8. f3-d4  f8-c5
;
;-----------------------------------------------------------------------
; Opening 20  $8E60  Ruy Lopez, exchange variation
;             manual: "Spanish Party (exchange variation)"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$46,$10,$20  ; 3. f1-b5  a7-a6
        .BYTE   $46,$55,$13,$22  ; 4. b5-c6  d7-c6
        .BYTE   $14,$34,$34,$43  ; 5. d2-d4  e5-d4
        .BYTE   $04,$34,$03,$43  ; 6. d1-d4  d8-d4
        .BYTE   $22,$34,$02,$13  ; 7. f3-d4  c8-d7
        .BYTE   $06,$25,$04,$02  ; 8. b1-c3  e8-c8
;
;-----------------------------------------------------------------------
; Opening 21  $8E80  Benoni defence
;             manual: "Benoni defence"
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$12,$32  ; 1. d2-d4  c7-c5
        .BYTE   $34,$44,$13,$23  ; 2. d4-d5  d7-d6
        .BYTE   $15,$35,$16,$26  ; 3. c2-c4  g7-g6
        .BYTE   $06,$25,$05,$16  ; 4. b1-c3  f8-g7
        .BYTE   $13,$33,$06,$25  ; 5. e2-e4  g8-f6
        .BYTE   $02,$13,$14,$24  ; 6. f1-e2  e7-e6
        .BYTE   $05,$41,$04,$06  ; 7. c1-g5  e8-g8
        .BYTE   $01,$22,$24,$33  ; 8. g1-f3  e6-d5
;
;-----------------------------------------------------------------------
; Opening 22  $8EA0  Scotch game
;             manual: "Scottish opening"  (Scotch four knights)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $14,$34,$34,$43  ; 3. d2-d4  e5-d4
        .BYTE   $22,$34,$06,$25  ; 4. f3-d4  g8-f6
        .BYTE   $06,$25,$05,$41  ; 5. b1-c3  f8-b4
        .BYTE   $34,$55,$11,$22  ; 6. d4-c6  b7-c6
        .BYTE   $02,$24,$13,$33  ; 7. f1-d3  d7-d5
        .BYTE   $33,$44,$22,$33  ; 8. e4-d5  c6-d5
;
;-----------------------------------------------------------------------
; Opening 23  $8EC0  King's Indian defence
;             manual: "King's Indian"  (Saemisch variation)
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$06,$25  ; 1. d2-d4  g8-f6
        .BYTE   $15,$35,$16,$26  ; 2. c2-c4  g7-g6
        .BYTE   $06,$25,$05,$16  ; 3. b1-c3  f8-g7
        .BYTE   $13,$33,$13,$23  ; 4. e2-e4  d7-d6
        .BYTE   $12,$22,$14,$34  ; 5. f2-f3  e7-e5
        .BYTE   $34,$44,$04,$06  ; 6. d4-d5  e8-g8
        .BYTE   $05,$41,$17,$27  ; 7. c1-g5  h7-h6
        .BYTE   $41,$23,$25,$37  ; 8. g5-e3  f6-h5
;
;-----------------------------------------------------------------------
; Opening 24  $8EE0  Caro-Kann defence
;             manual: "Caro-kann defence"  (classical, 4...Bf5)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$12,$22  ; 1. e2-e4  c7-c6
        .BYTE   $14,$34,$13,$33  ; 2. d2-d4  d7-d5
        .BYTE   $06,$25,$33,$44  ; 3. b1-c3  d5-e4
        .BYTE   $25,$33,$02,$35  ; 4. c3-e4  c8-f5
        .BYTE   $33,$21,$35,$26  ; 5. e4-g3  f5-g6
        .BYTE   $10,$30,$17,$27  ; 6. h2-h4  h7-h6
        .BYTE   $01,$22,$01,$13  ; 7. g1-f3  b8-d7
        .BYTE   $02,$24,$26,$53  ; 8. f1-d3  g6-d3
;
;-----------------------------------------------------------------------
; Opening 25  $8F00  Queen's Indian defence
;             manual: "Lady's Indian"
;-----------------------------------------------------------------------
        .BYTE   $14,$34,$06,$25  ; 1. d2-d4  g8-f6
        .BYTE   $15,$35,$14,$24  ; 2. c2-c4  e7-e6
        .BYTE   $01,$22,$11,$21  ; 3. g1-f3  b7-b6
        .BYTE   $11,$21,$02,$11  ; 4. g2-g3  c8-b7
        .BYTE   $02,$11,$05,$14  ; 5. f1-g2  f8-e7
        .BYTE   $03,$01,$04,$06  ; 6. e1-g1  e8-g8
        .BYTE   $06,$25,$25,$44  ; 7. b1-c3  f6-e4
        .BYTE   $04,$15,$44,$52  ; 8. d1-c2  e4-c3
;
;-----------------------------------------------------------------------
; Opening 26  $8F20  English opening
;             manual: "English opening"  (1.c4 Nf6 2.Nc3 e6 3.e4 (Mikenas))
;-----------------------------------------------------------------------
        .BYTE   $15,$35,$06,$25  ; 1. c2-c4  g8-f6
        .BYTE   $06,$25,$14,$24  ; 2. b1-c3  e7-e6
        .BYTE   $13,$33,$12,$32  ; 3. e2-e4  c7-c5
        .BYTE   $01,$22,$01,$22  ; 4. g1-f3  b8-c6
        .BYTE   $14,$34,$32,$43  ; 5. d2-d4  c5-d4
        .BYTE   $22,$34,$05,$41  ; 6. f3-d4  f8-b4
        .BYTE   $34,$55,$13,$22  ; 7. d4-c6  d7-c6
        .BYTE   $04,$74,$04,$03  ; 8. d1-d8  e8-d8
;
;-----------------------------------------------------------------------
; Opening 27  $8F40  Ruy Lopez, Berlin defence
;             manual: "Spanish Party (Berlin defence)"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$46,$06,$25  ; 3. f1-b5  g8-f6
        .BYTE   $03,$01,$25,$44  ; 4. e1-g1  f6-e4
        .BYTE   $14,$34,$05,$14  ; 5. d2-d4  f8-e7
        .BYTE   $04,$13,$44,$23  ; 6. d1-e2  e4-d6
        .BYTE   $46,$55,$11,$22  ; 7. b5-c6  b7-c6
        .BYTE   $34,$43,$23,$11  ; 8. d4-e5  d6-b7
;
;-----------------------------------------------------------------------
; Opening 28  $8F60  French defence
;             manual: "French defence"  (classical, 4.Bg5 Be7 5.e5)
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$24  ; 1. e2-e4  e7-e6
        .BYTE   $14,$34,$13,$33  ; 2. d2-d4  d7-d5
        .BYTE   $06,$25,$06,$25  ; 3. b1-c3  g8-f6
        .BYTE   $05,$41,$05,$14  ; 4. c1-g5  f8-e7
        .BYTE   $33,$43,$25,$13  ; 5. e4-e5  f6-d7
        .BYTE   $41,$63,$03,$14  ; 6. g5-e7  d8-e7
        .BYTE   $04,$14,$04,$06  ; 7. d1-d2  e8-g8
        .BYTE   $12,$32,$12,$32  ; 8. f2-f4  c7-c5
;
;-----------------------------------------------------------------------
; Opening 29  $8F80  Centre game
;             manual: "Central game"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $14,$34,$34,$43  ; 2. d2-d4  e5-d4
        .BYTE   $04,$34,$01,$22  ; 3. d1-d4  b8-c6
        .BYTE   $34,$23,$06,$25  ; 4. d4-e3  g8-f6
        .BYTE   $06,$25,$05,$41  ; 5. b1-c3  f8-b4
        .BYTE   $05,$14,$04,$06  ; 6. c1-d2  e8-g8
        .BYTE   $03,$05,$05,$04  ; 7. e1-c1  f8-e8
        .BYTE   $02,$35,$13,$23  ; 8. f1-c4  d7-d6
;
;-----------------------------------------------------------------------
; Opening 30  $8FA0  Danish gambit
;             manual: "Nordic gambit"
;-----------------------------------------------------------------------
        .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $14,$34,$34,$43  ; 2. d2-d4  e5-d4
        .BYTE   $15,$25,$43,$52  ; 3. c2-c3  d4-c3
        .BYTE   $02,$35,$52,$61  ; 4. f1-c4  c3-b2
        .BYTE   $05,$16,$06,$25  ; 5. c1-b2  g8-f6
        .BYTE   $06,$25,$01,$22  ; 6. b1-c3  b8-c6
        .BYTE   $01,$22,$05,$41  ; 7. g1-f3  f8-b4
        .BYTE   $04,$15,$13,$23  ; 8. d1-c2  d7-d6
;
;-----------------------------------------------------------------------
; Opening 31  $8FC0  English opening, reversed Sicilian
;             manual: "Sicilian attack"  (1.c4 e5)
;-----------------------------------------------------------------------
        .BYTE   $15,$35,$14,$34  ; 1. c2-c4  e7-e5
        .BYTE   $06,$25,$06,$25  ; 2. b1-c3  g8-f6
        .BYTE   $01,$22,$01,$22  ; 3. g1-f3  b8-c6
        .BYTE   $13,$23,$13,$33  ; 4. e2-e3  d7-d5
        .BYTE   $35,$44,$25,$33  ; 5. c4-d5  f6-d5
        .BYTE   $02,$46,$33,$52  ; 6. f1-b5  d5-c3
        .BYTE   $16,$25,$05,$23  ; 7. b2-c3  f8-d6
        .BYTE   $14,$34,$02,$13  ; 8. d2-d4  c8-d7
;
;-----------------------------------------------------------------------
; Opening 32  $8FE0  Ruy Lopez, Morphy defence
;             manual: "Spanish Party"  (Noah's ark line, 6.Bxf7+)
;-----------------------------------------------------------------------
BOOKEND .BYTE   $13,$33,$14,$34  ; 1. e2-e4  e7-e5
        .BYTE   $01,$22,$01,$22  ; 2. g1-f3  b8-c6
        .BYTE   $02,$46,$10,$20  ; 3. f1-b5  a7-a6
        .BYTE   $46,$37,$11,$31  ; 4. b5-a4  b7-b5
        .BYTE   $37,$26,$22,$30  ; 5. a4-b3  c6-a5
        .BYTE   $26,$62,$04,$15  ; 6. b3-f7  e8-f7
        .BYTE   $22,$43,$15,$14  ; 7. f3-e5  f7-e7
        .BYTE   $14,$34,$06,$25  ; 8. d2-d4  g8-f6
;
;
;***********************************************************************
;
;  RAM
;
;***********************************************************************
;
;  game record, 32 bytes (RRIOT RAM in the Chessmate)
;
RSRAM   .BLOCK  32
;
;  the VT100 part
;
VLEV    .BLOCK  1            ;level 0-7 (shown as 1-8)
COLOUR  .BLOCK  1            ;$FF: Chessmate plays white
VMODE   .BLOCK  1            ;0 player, 1 Chessmate thinks, 2 game over
FRESH   .BLOCK  1            ;<> 0: no move made yet
STATUS  .BLOCK  1            ;status text, see STTAB
MOVNO   .BLOCK  1            ;move number
ENTN    .BLOCK  1            ;keys typed
ENTBUF  .BLOCK  4            ;the move typed
EPT     .BLOCK  1            ;en passant square for the player
LPP     .BLOCK  1            ;the player's last move: piece letter,
LPF     .BLOCK  1            ;from, to (FF: none)
LPT     .BLOCK  1
LCP     .BLOCK  1            ;the last move of Chessmate
LCF     .BLOCK  1
LCT     .BLOCK  1
LSIDE   .BLOCK  1            ;LEGAL: $00 Chessmate, BK player
LF      .BLOCK  1            ;from square
LT      .BLOCK  1            ;to square
LIDX    .BLOCK  1            ;the piece
LTYPE   .BLOCK  3            ;kind, from, to
LDIF    .BLOCK  1            ;to - from
EPV     .BLOCK  1            ;square of the pawn taken en passant
FWD     .BLOCK  1            ;pawn direction
SV1     .BLOCK  1            ;SAFE: saved SQTAB bytes
SV2     .BLOCK  1
SV3     .BLOCK  1
ATQ     .BLOCK  1            ;SQATT: the square
ATS     .BLOCK  1
AMI     .BLOCK  1            ;ANYMOV: piece
CCRK    .BLOCK  1            ;CASTCK
CCDIR   .BLOCK  1
PROIDX  .BLOCK  1            ;promotion: the new piece
MVF     .BLOCK  1
MVT     .BLOCK  1
TMP     .BLOCK  1
TMP2    .BLOCK  1
IDX     .BLOCK  1
SQ      .BLOCK  1
PIECE2  .BLOCK  1
CURX    .BLOCK  1
CURY    .BLOCK  1
SAVX    .BLOCK  1
IOX     .BLOCK  1
IOY     .BLOCK  1
SPIN    .BLOCK  1
TYPED   .BLOCK  1            ;<> 0: a move is being typed
MOVED   .BLOCK  34           ;<> 0: the piece has moved
SNAP    .BLOCK  34           ;squares before Chessmate moves
SQTAB   .BLOCK  128          ;the piece on each square, $FF empty
SHADOW  .BLOCK  64           ;what is on each screen square
;
        .END

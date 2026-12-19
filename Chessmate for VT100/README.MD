# Commodore Chessmate – KIM-1 VT100 version 2: how to play

The Chessmate engine (Microchess 1.5 by Peter Jennings, Commodore Chessmate 1978) with its 32-opening book, on a KIM-1 with a VT100 terminal.

![screenshot](CHESSVTscreen.png)

## Start

1. Put the KIM-1 in TTY mode and connect an 80x24 VT100 (or compatible) terminal.
2. Load `CHESSVT.pap` (RAM needed: $2000-$3FFF).
3. Start (`2000 G`).

The board is drawn with your pieces at the bottom. Dark squares are solid (reverse video), and each piece shows its colour and letter, e.g. WP or BK. You play white.

## Making a move

Type the move as from-square and to-square, then press RETURN, for example `e2e4` RETURN. You can type upper or lower case. While you type, the move shows at **You**. BS (or DEL or ESC) takes back one key.

- **Castling:** move the king two squares (`e1g1` or `e1c1`). The rook moves along.
- **En passant:** move your pawn to the square behind the pawn you capture.
- **Promotion:** after the move, press Q, R, B or N. A spare queen is always available for your first queen. Other pieces (and a second queen) are only available after one of that kind has been captured. If no piece is available, the status shows "No piece to promote to".

An illegal move gives a bell and "Move not possible".

Chessmate then thinks: the cursor disappears and a spinner turns at the **Key** prompt. Its move appears at **I move**, for example `Bishop f8-b4`.

## Keys

| Key | Action |
|---|---|
| `e2e4` RET | your move |
| BS | back one key |
| N | new game, you play white |
| S | swap sides: Chessmate takes your pieces and moves. At the start of a game Chessmate plays white and uses its opening book. |
| L | next level, 1-8 (shown at **Level**) |
| R | redraw the screen |
| Q | quit to the KIM-1 monitor |

## Status line

- **Check**: your king is in check.
- **Checkmate, Chessmate wins** or **Checkmate, you win**
- **Stalemate, a draw**
- **I resign, you win**: Chessmate found no move it wanted to play.

After the game ends, only N, L, R and Q work.

## Levels

These are the eight levels of the Chessmate. Levels 5 and 6 are the same in the ROM. Approximate thinking times at 1 MHz (average / longest seen in test games):

| Level | Average | Longest |
|---|---|---|
| 1 | 4 s | 6 s |
| 2 | 5 s | 15 s |
| 3 | 6 s | 30 s |
| 4 (start) | 7 s | 30 s |
| 5, 6 | 20 s | 50 s |
| 7 | 35 s | 1.5 min |
| 8 | 1.2 min | 4 min |

Book moves come at once. The opening is picked at random when Chessmate plays white (S at the start of a game). Chessmate also uses the book as black, as long as your moves follow one of its openings.

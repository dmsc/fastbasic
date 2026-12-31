'----------- Graphics 7 BLIT + P/M demo -----------
'
' Four 13x15 soft sprites move diagonally, bouncing at the screen edges,
' over a saved playfield.  Each uses one of four pre-shifted images
' (shifted by 0..3 pixels), so BLIT always copies byte-aligned 4-byte
' rows on the 40-byte screen.
'
' Four P/M players slide horizontally above the playfield.  A hidden
' 4K-aligned screen buffer is updated during the frame and flipped
' during vertical retrace; P/M horizontal positions are updated in the
' same vertical blank.

GRAPHICS 7+16
' In Graphics 7, COLOR 1..3 use color registers 0..2; register 4 is
' the background (already black after GRAPHICS).
SETCOLOR 0, 9, 6
SETCOLOR 1, 12, 8
SETCOLOR 2, 2, 10

SCREEN = DPEEK(88)
DIM PLAYFIELD(3839) BYTE
' Allocate enough room to align the second 3840-byte screen to a 4K
' boundary: ANTIC wraps screen addresses within a 4K page.
DIM BACKBUF(7934) BYTE
DIM SPRITES(239) BYTE
PADR = ADR(PLAYFIELD)
SADR = ADR(SPRITES)
HIDE = (ADR(BACKBUF)+4095)&$F000
DL4 = DPEEK(560)+4
BUFSUM = SCREEN+HIDE

' P/M graphics: four players stacked vertically.
PMGRAPHICS 2
SETCOLOR -4, 3, 14
SETCOLOR -3, 13, 14
SETCOLOR -2, 9, 14
SETCOLOR -1, 11, 14
DATA PSHIP() BYTE = $18,$3C,$7E,$FF,$DB,$FF,$7E,$3C
MSET PMADR(0), 512, 0
' P/M byte offset = screen row + 4.
MOVE ADR(PSHIP), PMADR(0)+12, 8
MOVE ADR(PSHIP), PMADR(1)+32, 8
MOVE ADR(PSHIP), PMADR(2)+52, 8
MOVE ADR(PSHIP), PMADR(3)+72, 8

' Draw the playfield.
MSET SCREEN, 3840, 0
COLOR 1
PLOT 0,0 : DRAWTO 159,0 : DRAWTO 159,95 : DRAWTO 0,95 : DRAWTO 0,0
FOR I=0 TO 159 STEP 16
  PLOT I,0 : DRAWTO I,95
NEXT I
FOR I=0 TO 95 STEP 16
  PLOT 0,I : DRAWTO 159,I
NEXT I
COLOR 2
PLOT 0,0 : DRAWTO 159,95
PLOT 159,0 : DRAWTO 0,95
COLOR 3
FOR I=0 TO 15
  PLOT 4+I*10, 8+(I*13 MOD 80)
NEXT I

' Save the whole 40x96 screen into an array.
BLIT SCREEN, PADR, 40, 96, 40, 40

' Draw four 13x15 copies shifted by 0..3 pixels in temporary cells.
MSET SCREEN, 3840, 0
FOR S=0 TO 3
  @DrawSprite 16*S+S, 0
NEXT S
' Save each pre-shifted 4x15-byte cell into one 16-byte-per-row
' sprite array: the image for shift S starts at SADR+4*S.
FOR S=0 TO 3
  BLIT SCREEN+4*S, SADR+4*S, 4, 15, 40, 16
NEXT S
' Restore the playfield before starting the game loop.
BLIT PADR, SCREEN, 40, 96, 40, 40
' Clear the hidden screen buffer to the same playfield.
BLIT PADR, HIDE, 40, 96, 40, 40

' Soft sprite state:
'   DX/DY = direction flags (1 = right/down, 0 = left/up)
'   B = screen byte column (0..36)
'   P = pixel shift (0..3) times 4 (0,4,8,12)
'   O = screen byte offset (row*40+B)
'   N = screen byte offsets currently drawn in the hidden buffer
' Sprites 0/2 move right, sprites 1/3 move left;
' sprites 0/1 move down, sprites 2/3 move up.
DATA DX() BYTE = 1,0,1,0
DATA DY() BYTE = 1,1,0,0
DATA B()  BYTE = 4,13,22,31
DATA P()  BYTE = 0,0,0,0
DATA O()  WORD = 324,973,1622,2591
DATA N()  WORD = 324,973,1622,2591

' Player state:
DATA PMX() BYTE = 0, 48, 96, 144

' Move one soft sprite
PROC MoveSprite I
  ' Read from arrays
  SB = B(I)
  SP = P(I)
  SO = O(I)
  SN = N(I)

  ' Erase the old sprite from the hidden screen buffer.
  BLIT PADR+SN, HIDE+SN, 4, 15, 40, 40

  ' Save the displayed position for the next hidden-buffer erase.
  N(I) = SO

  ' Update sprite position for the next frame.
  IF DX(I)
    ' Positive X
    SP = SP + 4
    IF SP > 12
      SP = 0 : SB = SB + 1 : SO = SO + 1
      IF SB = 35 THEN DX(I) = 0
    ENDIF
  ELSE
    ' Negative X
    SP = SP - 4
    IF SP < 0
      SP = 12 : SB = SB - 1 : SO = SO - 1
      IF SB = 0 THEN DX(I) = 1
    ENDIF
  ENDIF

  IF DY(I)
    SO = SO + 40
    IF SO > 3200 THEN DY(I) = 0
  ELSE
    SO = SO - 40
    IF SO < 40 THEN DY(I) = 1
  ENDIF

  ' Draw the new sprite into the hidden screen buffer.
  BLIT SADR+SP, HIDE+SO, 4, 15, 16, 40

  ' Write to arrays
  B(I) = SB
  P(I) = SP
  O(I) = SO
ENDPROC

POKE 77,0
REPEAT

  FOR I=0 TO 3
    @MoveSprite I
  NEXT

  ' Move P/M players 0/2 right and 1/3 left, wrapping at the edges.
  FOR I=0 TO 3
    PMX(I) = PMX(I) + 1
    IF PMX(I) = 212
      PMX(I) = 36
    ENDIF
    INC I
    PMX(I) = PMX(I) - 1
    IF PMX(I) = 36
      PMX(I) = 212
    ENDIF
  NEXT

  ' Wait for vertical retrace, display the completed buffer, toggle
  ' buffers, and update all P/M horizontal positions during the blank.
  PAUSE 0
  DPOKE DL4, HIDE
  HIDE = BUFSUM-HIDE
  FOR I=0 TO 3
    PMHPOS I, PMX(I)
  NEXT
UNTIL KEY()

GRAPHICS 0

PROC DrawSprite PX PY
  ' Draw a 13x15 creature in colors 1..3, relative to PX,PY.
  COLOR 1
  PLOT PX+5,PY+0  : DRAWTO PX+7,PY+0
  PLOT PX+4,PY+1  : DRAWTO PX+8,PY+1
  PLOT PX+3,PY+2  : DRAWTO PX+9,PY+2
  PLOT PX+2,PY+3  : DRAWTO PX+10,PY+3
  PLOT PX+1,PY+4  : DRAWTO PX+11,PY+4
  PLOT PX+0,PY+5  : DRAWTO PX+12,PY+5
  PLOT PX+0,PY+6  : DRAWTO PX+12,PY+6
  PLOT PX+1,PY+7  : DRAWTO PX+11,PY+7
  PLOT PX+2,PY+8  : DRAWTO PX+10,PY+8
  PLOT PX+3,PY+9  : DRAWTO PX+9,PY+9
  PLOT PX+4,PY+10 : DRAWTO PX+8,PY+10
  PLOT PX+5,PY+11 : DRAWTO PX+7,PY+11
  COLOR 2
  PLOT PX+3,PY+12 : DRAWTO PX+9,PY+12
  COLOR 1
  PLOT PX+2,PY+13 : DRAWTO PX+4,PY+13
  PLOT PX+8,PY+13 : DRAWTO PX+10,PY+13
  PLOT PX+1,PY+14 : DRAWTO PX+3,PY+14
  PLOT PX+9,PY+14 : DRAWTO PX+11,PY+14
  COLOR 3
  PLOT PX+4,PY+5 : PLOT PX+8,PY+5
  PLOT PX+4,PY+6 : PLOT PX+8,PY+6
ENDPROC

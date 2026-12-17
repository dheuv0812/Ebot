
; export symbols
                  XDEF Entry, _Startup ; export ?Entry? symbol
                  ABSENTRY Entry ; for absolute assembly: mark this as application entry point

; Include derivative-specific definitions
                  INCLUDE 'derivative.inc'

; Liquid Crystal Display Equates
;-------------------------------
CLEAR_HOME      EQU $01 ; Clear the display and home the cursor
INTERFACE       EQU $38 ; 8 bit interface, two line display
CURSOR_OFF      EQU $0C ; Display on, cursor off
SHIFT_OFF       EQU $06 ; Address increments, no character shift
LCD_SEC_LINE      EQU 64 ; Starting addr. of 2nd line of LCD
 
; LCD Addresses
LCD_CNTR        EQU PTJ ; LCD Control Register: E = PJ7, RS = PJ6
LCD_DAT         EQU PORTB ; LCD Data Register: D7 = PB7, ... , D0 = PB0
LCD_E           EQU $80 ; LCD E-signal pin
LCD_RS          EQU $40 ; LCD RS-signal pin

; Other codes
NULL              EQU 00 ; The string ?null terminator?
CR                EQU $0D ; ?Carriage Return? character
SPACE             EQU ' ' ; The ?space? character

; States
START           EQU 0
FWD             EQU 1
REV_TRN         EQU 2
ALL_STP         EQU 3
TURN_R          EQU 4
ADJUST          EQU 5

; Important timer delays
T_REV           EQU 6000   ; Time bot takes to reverse after touching front bumper
T_REV_TRN       EQU 4000   ; Time it takes for bot to do 180 turn
T_MOVE_FORWARD  EQU 9000   ; Delay to move bot forward before turn 


;TOF Delays (at 23 Hz or 44ms per tick)
TURN_INT        EQU 9  ; about half a second



; variable/data section
                  ORG $3800
;---------------------------------------------------------------------------
; Storage Registers (9S12C32 RAM space: $3800 ... $3FFF)                 
SENSOR_LINE     FCB $01            ; Storage for guider sensor readings
SENSOR_BOW      FCB $23            ; Initialized to test values
SENSOR_PORT     FCB $45
SENSOR_MID      FCB $67
SENSOR_STBD     FCB $89
SENSOR_NUM      RMB 1
TEMP            RMB 1 ; Temporary location


;Baseline sensor values
; This is the darkest (highest) value measured by each sensor
; by centering it on a black line
BASE_BOW        FCB $A0
BASE_PORT       FCB $86
BASE_MID        FCB $A0
BASE_STBD       FCB $80
BASE_LINE       FCB $C0

;Sensor Variances
; Firstly, the max variance is calculated by subtracting
; Darkest value (baseline) - White value
; Then the values below are chosen to be less than this max variance value.
; To ensure that the sensor doesn't pick up noise.
; The greater the variance value, the "wider" the bot will see the black line
; As long as the variance is less than the calculated max variance, then
; guider values should be accurate

VAR_LINE        FCB $29
VAR_BOW         FCB $30
VAR_PORT        FCB $37
VAR_MID         FCB $3D
VAR_STBD        FCB $39 




T_FWD           ds.b 1 ; FWD time
T_PRETURN       ds.b 1 ; Storage for preturn time
T_TURN          ds.b 1

TOF_COUNTER     dc.b 0 ; The timer, incremented at 23Hz
CRNT_STATE      dc.b 3 ; current state register
TEN_THOUS       ds.b 1 ; 10,000 digit
THOUSANDS       ds.b 1 ; 1,000 digit
HUNDREDS        ds.b 1 ; 100 digit
TENS            ds.b 1 ; 10 digit
UNITS           ds.b 1 ; 1 digit
BCD_SPARE       ds.b 2 ;Extra space for decimal point and string terminator
NO_BLANK        ds.b 1 ; Used in ?leading zero? blanking by BCD2ASC

TOP_LINE        RMB 20             ; Top line of display
                FCB NULL           ; terminated by null

BOT_LINE        RMB 20             ; Bottom line of display
                FCB NULL           ; terminated by null

CLEAR_LINE      FCC '                 '; MAYBE SHOULD BE 20??
                FCB NULL ; terminated by null


; code section
                  ORG $4000 ; Start of program text (FLASH memory)
;---------------------------------------------------------------------------
; Initialization
Entry:
_Startup:
                  LDS #$4000 ; Initialize the stack pointer
                  BSET DDRA,%00000011              ; STAR_DIR, PORT_DIR N
                  BSET DDRT,%00110000
                  CLI ; Enable interrupts
                  JSR INIT ; Initialize ports
                  JSR openADC ; Initialize the ATD
                  JSR openLCD ; Initialize the LCD
                  
                  JSR ENABLE_TOF                        
                                                                  
                  LDX #msg1             ; display fixed messages                 
                  JSR putsLCD                                                                                       
                  LDAA #$C0            
                  JSR cmd2LCD                                 
                  LDX #msg2                            
                  JSR putsLCD                            
                                                 
                  
; -- Main Loop ----------------------------------------------
MAIN              JSR G_LEDS_ON     ; Enable guider LEDs
                  JSR READ_SENSORS  ; Read guider sensors
                  JSR G_LEDS_OFF    ; Disable guider LEDs
                                       
                  JSR UPDT_DISPL       ; Display subroutine
                  LDAA CRNT_STATE   ; Load current state and..
                  JSR DISPATCHER    ; ..enter state dispatcher
                  BRA MAIN          ; Loop forever


; ===============================================
DISPATCHER        CMPA #START
                  BNE NOT_START
                  JSR START_ST
                  BRA DISP_EXIT
                  
NOT_START         CMPA #FWD
                  BNE NOT_FWD
                  JSR FWD_ST
                  BRA DISP_EXIT
                  
NOT_FWD           CMPA #REV_TRN
                  BNE NOT_REV_TRN
                  JSR REV_TRN_ST 
                  BRA DISP_EXIT
                  
NOT_REV_TRN       CMPA #ADJUST
                  BNE NOT_ADJUST
                  JSR ADJUST_ST
                  BRA DISP_EXIT
                  
NOT_ADJUST        CMPA #TURN_R
                  BNE NOT_TURN_R
                  JSR TURN_R_ST
                  BRA DISP_EXIT
                                                                               
NOT_TURN_R        CMPA #ALL_STP
                  BNE NOT_ALL_STP
                  JSR ALL_STP_ST
                  BRA DISP_EXIT
                  
NOT_ALL_STP       SWI                                      
DISP_EXIT         RTS                   


                  
;------------------------------------------
;Start state
                  
START_ST          BRCLR PORTAD0,$04,NO_FWD
                  JSR INIT_FWD
                  MOVB #FWD,CRNT_STATE
                  BRA START_EXIT
                  
NO_FWD            NOP                  
START_EXIT        RTS



;-------------------------------------------------
; Forward state

FWD_ST            BRSET PORTAD0,$04,NO_FWD_BMP 
                  JSR  INIT_REV                ; If fwd bmp then start reversing
                  LDY  #T_REV              
                  JSR  del_50us
                  JSR  INIT_R_TRN             ; Turn 180 degrees
                  LDY  #T_REV_TRN          
                  JSR  del_50us
                  MOVB #REV_TRN,CRNT_STATE     
                  JMP  FWD_EXIT         
                                            
NO_FWD_BMP        BRSET PORTAD0,$08,NO_REAR_BMP 
                  JSR  INIT_ALL_STP            
                  MOVB #ALL_STP,CRNT_STATE    ; Update state to ALL_STP
                  JMP  FWD_EXIT
                  
NO_REAR_BMP       LDAA SENSOR_BOW   ; Sensor A check
                  ADDA VAR_BOW
                  CMPA BASE_BOW     ; If black line
                  BPL  NO_ADJUST    ; then branch
                                     
                  LDAA SENSOR_MID   ; Sensor C check
                  ADDA VAR_MID
                  CMPA BASE_MID     
                  BPL  NO_ADJUST  
                  
                  LDAA SENSOR_LINE  
                  ADDA VAR_LINE     
                  CMPA BASE_LINE
                  BPL  DO_RIGHT_ADJ   
                  
                  LDAA SENSOR_LINE  
                  SUBA VAR_LINE     
                  CMPA BASE_LINE
                  BMI  DO_LEFT_ADJ  
                  
                   
NO_ADJUST         LDAA SENSOR_STBD ; Check if black line on right 
                  ADDA VAR_STBD
                  CMPA BASE_STBD     
                  BPL DO_RIGHT_TRN     
                  BMI FWD_EXIT                      
                  
DO_RIGHT_TRN      LDY #T_MOVE_FORWARD 
                  JSR del_50us
                  JSR INIT_R_TRN          ; set up motors for turn
                  MOVB #TURN_R,CRNT_STATE
                  LDY #5500               ; delay for some time
                  JSR del_50us
                  BRA FWD_EXIT                                                 
                             
DO_RIGHT_ADJ      JSR INIT_R_TRN           ;prep motors for right motion
                  MOVB #ADJUST,CRNT_STATE    
                  BRA FWD_EXIT
                  
DO_LEFT_ADJ       JSR  INIT_L_TRN          ; prep motos for left motion
                  MOVB #ADJUST,CRNT_STATE    
                  BRA FWD_EXIT                      
                 
FWD_EXIT          RTS  




;--------------------------------------------------------------------------- 
;Right turn state
TURN_R_ST         LDAA TOF_COUNTER    ; If Tc > Time turn then
                  CMPA T_TURN         ; the robot shoud look for line again
                  BLO  EXIT_TURN      ; Otherwise exit  routine
                  LDAA SENSOR_BOW       
                  ADDA VAR_BOW
                  CMPA BASE_BOW
                  BMI  NO_TURN         
                  MOVB #FWD,CRNT_STATE 
                  JSR  INIT_FWD        
                  BRA  EXIT_TURN                  
NO_TURN           NOP                  
EXIT_TURN         RTS  
           
                  



;--------------------------------------------------------------------------- 
;All Stop state
ALL_STP_ST        BRSET PORTAD0,$04,NO_START ; If FWD_BUMP
                  BCLR PTT,%00110000 ; initialize the START state (both motors off)
                  MOVB #START,CRNT_STATE ; set the state to START
                  BRA ALL_STP_EXIT ; and return
NO_START          NOP ; Else
ALL_STP_EXIT      RTS ; return to the MAIN routine




;-------------------------------------------------------I�m-------------------- 
;Reverse turn 180 degree state
REV_TRN_ST        LDAA SENSOR_BOW
                  ADDA VAR_BOW
                  CMPA BASE_BOW         
                  BMI NO_REV_TRN      
                  MOVB #FWD,CRNT_STATE  
                  JSR INIT_FWD
                  BRA REV_TRN_EXIT
                  
NO_REV_TRN        NOP
REV_TRN_EXIT      RTS
                 

                                                                      
;---------------------------------------------------------------------------               
;Adjustment state                                                                        
ADJUST_ST         MOVB #FWD,CRNT_STATE
                  JSR INIT_FWD
                  RTS                          
                           

              
;=========== State Initialization Routines ==============================

INIT_FWD        BCLR PORTA,%00000011  ; Set FWD direction for both motors
                BSET PTT,  %00110000  ; Turn on both motors
                RTS
              
INIT_REV        BSET PORTA,%00000011  ; Set REV direction for both motors
                BSET PTT,  %00110000  ; Turn on both motors
                RTS
                                                                                                    
INIT_R_TRN      BSET PORTA,%00000010  ; Set REV direction for right motor
                BCLR PORTA,%00000001  ; Set FWD direction for left motor
                RTS
                  
INIT_L_TRN      BSET PORTA,%00000001  ; Set REV direction for left motor                
                BCLR PORTA,%00000010  ; Set FWD direction for right motor
                RTS             
                          
INIT_ALL_STP    BCLR PTT,  %00110000  ; Turn off both motors
                RTS                          


;________________ ____________________
; Initailizations
INIT              BCLR DDRAD,$FF    ; Make PORTAD an input (DDRAD @ $0272)
                  BSET DDRA, $FF    ; Make PORTA an output (DDRA @ $0002)
                  BSET DDRB, $FF    ; Make PORTB an output (DDRB @ $0003)
                  BSET DDRJ, $C0    ; Make pins 7,6 of PTJ outputs (DDRJ @ $026A)
                  RTS


G_LEDS_ON       BSET PORTA,%00100000 ; Set bit 5
                RTS

G_LEDS_OFF      BCLR PORTA,%00100000 ; Clear bit 5
                RTS


openADC           MOVB #$C0,ATDCTL2 ; was 80 Turn on ADC (ATDCTL2 @ $0082)
                  LDY #1            ; Wait for 50 us for ADC to be ready
                  JSR del_50us
                  MOVB #$00,ATDCTL3 ; was $20 4 conversions on channel AN1 (ATDCTL3 @ $0083)
                  MOVB #$85,ATDCTL4 ; was $97 8-bit resolution, prescaler=48 (ATDCTL4 @ $0084)
                  BSET ATDDIEN,$0C  ;configure pins AN03,AN02 as digital inputs
                  RTS
                  
READ_SENSORS    CLR SENSOR_NUM     ; Select sensor number 0
                LDX #SENSOR_LINE     ; Point at the start of the sensor array
rs_main_loop:   LDAA SENSOR_NUM      ; Select the correct sensor input
                JSR SELECT_SENSOR    ; on the hardware
                LDY #400              ; 20 ms delay to allow the
                JSR del_50us      ; sensor to stabilize
                LDAA #%10000001       ; Start A/D conversion on AN1
                STAA ATDCTL5
                BRCLR ATDSTAT0,$80,*  ; Repeat until A/D signals done
                LDAA ATDDR0L        ; A/D conversion is complete in ATDDR0L
                STAA 0,X          ; so copy it to the sensor register
                CPX #SENSOR_STBD      ; If this is the last reading
                BEQ rs_exit       ; Then exit
                INC SENSOR_NUM        ; Else, increment the sensor number
                INX               ; and the pointer into the sensor array
                BRA rs_main_loop      ; and do it again
rs_exit:        RTS


SELECT_SENSOR   PSHA               ; Save the sensor number for the moment
                LDAA PORTA            ; Clear the sensor selection bits to zeros
                ANDA #%11100011 
                STAA TEMP             ; and save it into TEMP
                PULA               ; Get the sensor number
                ASLA                  ; Shift the selection number left, twice
                ASLA 
                ANDA #%00011100      ; Clear irrelevant bit positions
                ORAA TEMP           ; OR it into the sensor bit positions
                STAA PORTA         ; Update the hardware
                RTS


;---------------------------------------------------------------------------
; Initialize the LCD
openLCD   LDY  #2000         ; Wait 100 ms for LCD to be ready
          JSR  del_50us 
          LDAA #INTERFACE   ; Set 8-bit data, 2-line display, 5x8 font
          JSR  cmd2LCD 
          LDAA #CURSOR_OFF  ; Display on, cursor off, blinking off
          JSR  cmd2LCD 
          LDAA #SHIFT_OFF   ; Move cursor right (address increments, no char. shift)
          JSR  cmd2LCD 
          LDAA #CLEAR_HOME  ; Clear the display and home the cursor
          JSR  cmd2LCD 
          LDY  #40           ; Wait 2 ms until "clear display" command is complete
          JSR  del_50us
          RTS
          
cmd2LCD   BCLR LCD_CNTR,LCD_RS    ; Select the LCD Instruction register
          JSR dataMov             ; Send data to IR or DR of the LCD
          RTS


putcLCD   BSET LCD_CNTR,LCD_RS    ; select the LCD Data register
          JSR dataMov             ; send data to IR or DR of the LCD
          RTS

putsLCD   LDAA 1,X+               ; get one character from the string
          BEQ donePS              ; reach NULL character?
          JSR putcLCD
          BRA putsLCD
donePS    RTS

dataMov   BSET LCD_CNTR,LCD_E     ; pull the LCD E-sigal high
          STAA LCD_DAT            ; send the 8 bits of data to LCD
          NOP
          NOP
          NOP
          BCLR LCD_CNTR,LCD_E     ; pull the E signal low to complete the write operation
          LDY #1                  ; adding this delay will complete the internal
          JSR del_50us            ; operation for most instructions
          RTS

;Messages for displaying
msg1              dc.b "Battery Volt ",0 ;
msg2              dc.b "State ",0
state_names       dc.b "START  ",0
                  dc.b "FWD    ",0
                  dc.b "REV_TRN",0
                  dc.b "ALL_STP",0
                  dc.b "TURN_R ",0
                  dc.b "ADJUST ",0
                  
                  
;---------------------------------------------------------------------------
UPDT_DISPL    MOVB #$90,ATDCTL5     ; R-just., uns., sing. conv., mult., ch=0, start
              BRCLR ATDSTAT0,$80,*  ; Wait until the conver. seq. is complete
              LDAA ATDDR0L          ; Load the ch0 result - battery volt - into A
              LDAB #39              ; AccB = 39
              MUL                   ; AccD = 1st result x 39
              ADDD #600             ; AccD = 1st result x 39 + 600
              JSR int2BCD
              JSR BCD2ASC
              LDAA #$8C             ;move LCD cursor to the 1st row, end of msg1 (5 characters long)
              JSR cmd2LCD           
              LDAA TEN_THOUS        ; Gradually output the battery voltage, 
              JSR putcLCD           ; Character by character
              LDAA THOUSANDS
              JSR putcLCD
              LDAA #'.'
              JSR putcLCD
              LDAA HUNDREDS
              JSR putcLCD 
              
              LDAA #$C7          ; Move LCD cursor to the 2nd row, end of msg2
              JSR cmd2LCD ;
              LDAB CRNT_STATE    ; Load current state
              LSLB 
              LSLB 
              LSLB 
              LDX #state_names    ; Load address of state name to display on LCD
              ABX 
              JSR putsLCD 
              RTS



;------------------------------------------------------------------------
int2BCD       XGDX
              LDAA #0 
              STAA TEN_THOUS
              STAA THOUSANDS
              STAA HUNDREDS
              STAA TENS
              STAA UNITS
              STAA BCD_SPARE
              STAA BCD_SPARE+1

              CPX #0 
              BEQ CON_EXIT 

              XGDX
              LDX #10 
              IDIV 
              STAB UNITS 
              CPX #0
              BEQ CON_EXIT

              XGDX
              LDX #10
              IDIV
              STAB TENS
              CPX #0
              BEQ CON_EXIT

              XGDX 
              LDX #10 
              IDIV
              STAB HUNDREDS
              CPX #0
              BEQ CON_EXIT

              XGDX 
              LDX #10 
              IDIV
              STAB THOUSANDS
              CPX #0
              BEQ CON_EXIT

              XGDX 
              LDX #10 
              IDIV
              STAB TEN_THOUS

CON_EXIT      RTS

;---------------------------------------------------------------------------
BCD2ASC       LDAA #0 
              STAA NO_BLANK

C_TTHOU       LDAA TEN_THOUS 
              ORAA NO_BLANK
              BNE NOT_BLANK1

ISBLANK1      LDAA #' '
              STAA TEN_THOUS 
              BRA C_THOU 

NOT_BLANK1    LDAA TEN_THOUS 
              ORAA #$30 
              STAA TEN_THOUS
              LDAA #$1 
              STAA NO_BLANK

C_THOU        LDAA THOUSANDS 
              ORAA NO_BLANK 
              BNE NOT_BLANK2

ISBLANK2      LDAA #' ' 
              STAA THOUSANDS 
              BRA C_HUNS 

NOT_BLANK2    LDAA THOUSANDS 
              ORAA #$30
              STAA THOUSANDS
              LDAA #$1
              STAA NO_BLANK

C_HUNS        LDAA HUNDREDS 
              ORAA NO_BLANK 
              BNE NOT_BLANK3

ISBLANK3      LDAA #' ' 
              STAA HUNDREDS 
              BRA C_TENS 

NOT_BLANK3    LDAA HUNDREDS 
              ORAA #$30
              STAA HUNDREDS
              LDAA #$1
              STAA NO_BLANK

C_TENS        LDAA TENS 
              ORAA NO_BLANK 
              BNE NOT_BLANK4

ISBLANK4      LDAA #' ' 
              STAA TENS 
              BRA C_UNITS 

NOT_BLANK4    LDAA TENS 
              ORAA #$30
              STAA TENS

C_UNITS       LDAA UNITS 
              ORAA #$30
              STAA UNITS

              RTS


del_50us  PSHX          ; (2 E-clk) Protect the X register
eloop     LDX #300      ; (2 E-clk) Initialize the inner loop counter
iloop     NOP           ; (1 E-clk) No operation
          DBNE X,iloop  ; (3 E-clk) If the inner cntr not 0, loop again
          DBNE Y,eloop  ; (3 E-clk) If the outer cntr not 0, loop again
          PULX          ; (3 E-clk) Restore the X register
          RTS           ; (5 E-clk) Else return
                  
ENABLE_TOF        LDAA #%10000000
                  STAA TSCR1      ; Enable TCNT
                  STAA TFLG2      ; Clear TOF
                  LDAA #%10000100 ; Enable TOI and select prescale factor equal to 16
                  STAA TSCR2
                  RTS

TOF_ISR           INC TOF_COUNTER
                  LDAA #%10000000 ; Clear
                  STAA TFLG2      ; TOF
                  RTI
                    
                       
;---------------------------------------------------
; Interrupt Vectors
                  ORG     $FFFE
                  DC.W    Entry ; Reset Vector
                  ORG     $FFDE
                  DC.W    TOF_ISR ; Timer Overflow Interrupt Vector



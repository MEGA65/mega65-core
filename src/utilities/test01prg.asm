         * = $0801

         ; (scope removed)
         !word @next, 10; Next line and current line number
         !text $97, "2,0:", $9e, " 2014", $AA, "65",0; POKE 2,0 : SYS 2014+65
@next:   !word 0

         !if * > 2079 { !error "checkpc failed" }
         !fill (2079) - *
         lda $0400
         adc #$01
         sta $0400
         and #$0f
         sta $d020
         rts

         ; (scend removed)


%define MAXPIX (320 * 240)

section .data
clear:   db 27, "[2J"
reset:   db 27, "[0m", 10

section .bss
inbuf:   resb 65536
inpos:   resq 1
inlen:   resq 1
gtab:    resb 512              ; global rules: symbol -> 2 characters
ltab:    resb 512              ; local rules for the current strand
gstack:  resb 256
lstack:  resb 256
gsp:     resq 1
lsp:     resq 1
width:   resq 1
height:  resq 1
fps:     resq 1                ; frames per second x 1000
levels:  resq 1
pixels:  resq 1                ; width x height
delay:   resq 2
step:    resq 1                ; draw every step-th pixel
winsize: resw 4                ; terminal rows, columns
planes:  resb MAXPIX * 3       ; red, green, blue
out:     resb MAXPIX * 24 + 4096

section .text
global _start

; next byte of the file in eax, or -1 at the end
raw:
    mov rax, [inpos]
    cmp rax, [inlen]
    jl .have
    xor eax, eax               ; read more
    xor edi, edi
    mov rsi, inbuf
    mov edx, 65536
    syscall
    test rax, rax
    jle .end
    mov [inlen], rax
    xor eax, eax
.have:
    movzx edx, byte [inbuf + rax]
    inc rax
    mov [inpos], rax
    cmp edx, 13                ; ignore Windows line endings
    je raw
    mov eax, edx
    ret
.end:
    mov eax, -1
    ret

; next character after undoing the global substitutions
gchar:
    mov rbx, [gsp]
    test rbx, rbx
    jz .fresh
    dec rbx
    mov [gsp], rbx
    movzx eax, byte [gstack + rbx]
    jmp .expand
.fresh:
    call raw
    cmp eax, -1
    je .done
.expand:
    cmp byte [gtab + rax * 2], 0
    je .done
    mov rbx, [gsp]
    mov dl, [gtab + rax * 2 + 1]
    mov [gstack + rbx], dl     ; save the second character
    inc qword [gsp]
    movzx eax, byte [gtab + rax * 2]
    jmp .expand
.done:
    ret

; next RLE letter of the strand as a number 0-51, or -1 at the end of it
letter:
    mov rbx, [lsp]
    test rbx, rbx
    jz .fresh
    dec rbx
    mov [lsp], rbx
    movzx eax, byte [lstack + rbx]
    jmp .expand
.fresh:
    call gchar
    cmp eax, -1
    je .done
    cmp eax, 10
    je .end
.expand:
    cmp byte [ltab + rax * 2], 0
    je .value
    mov rbx, [lsp]
    mov dl, [ltab + rax * 2 + 1]
    mov [lstack + rbx], dl
    inc qword [lsp]
    movzx eax, byte [ltab + rax * 2]
    jmp .expand
.value:
    cmp eax, 'a'
    jl .upper
    sub eax, 'a' - 26
    ret
.upper:
    sub eax, 'A'
    ret
.end:
    mov eax, -1
.done:
    ret

; read a header number into r8 (x1000), so "10" and "10.0" both work
number:
    xor r8d, r8d
    mov r9d, 1000
    xor r10d, r10d             ; 1 after a decimal point
.next:
    call raw
    cmp eax, '.'
    je .point
    sub eax, '0'
    cmp eax, 9
    ja .done
    test r10d, r10d
    jnz .fraction
    imul r8, r8, 10
    imul eax, eax, 1000
    add r8, rax
    jmp .next
.fraction:
    mov ebx, eax
    mov eax, r9d
    xor edx, edx
    mov ecx, 10
    div ecx
    mov r9d, eax
    imul eax, ebx
    add r8, rax
    jmp .next
.point:
    mov r10d, 1
    jmp .next
.done:
    ret

; add the number in eax (0-255) to the output at rdi
decimal:
    xor ecx, ecx
    mov ebx, 10
.split:
    xor edx, edx
    div ebx
    push rdx
    inc ecx
    test eax, eax
    jnz .split
.put:
    pop rax
    add al, '0'
    stosb
    loop .put
    mov al, ';'
    stosb
    ret

; add the colour of pixel rsi as "R;G;B;"
colour:
    movzx eax, byte [planes + rsi]
    call decimal
    movzx eax, byte [planes + MAXPIX + rsi]
    call decimal
    movzx eax, byte [planes + MAXPIX * 2 + rsi]
    jmp decimal

; write rdx bytes from rsi to the screen
print:
    mov eax, 1
    mov edi, 1
    syscall
    test rax, rax
    jle quit
    add rsi, rax
    sub rdx, rax
    jnz print
    ret

_start:
    ; header: width height fps levels
%macro header 1
    call number
    mov rax, r8
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov [%1], rax
%endmacro
    header width
    header height
    call number
    mov [fps], r8
    header levels

    mov rax, [width]
    imul rax, [height]
    mov [pixels], rax
    test rax, rax
    jz quit
    cmp rax, MAXPIX
    ja quit
    cmp qword [fps], 0
    je quit
    cmp qword [levels], 2
    jl quit

    mov rax, 1000000000000     ; nanoseconds per frame
    xor edx, edx
    div qword [fps]
    xor edx, edx
    mov ecx, 1000000000
    div rcx
    mov [delay], rax
    mov [delay + 8], rdx

rules:                         ; second line: the global rules
    call raw
    cmp eax, 10
    je started
    cmp eax, -1
    je quit
    mov r12d, eax
    call raw
    mov [gtab + r12 * 2], al
    call raw
    mov [gtab + r12 * 2 + 1], al
    jmp rules

started:
    mov rsi, clear
    mov edx, 4
    call print

frame:
    xor r15d, r15d             ; colour plane 0, 1, 2
strand:
    call gchar
    cmp eax, -1
    je quit
local:                         ; local rules end at a space
    cmp eax, ' '
    je body
    mov r12d, eax
    call gchar
    mov [ltab + r12 * 2], al
    call gchar
    mov [ltab + r12 * 2 + 1], al
    call gchar
    cmp eax, -1
    je quit
    jmp local
body:
    imul r14, r15, MAXPIX      ; where this plane starts
    xor r13d, r13d             ; pixel number
run:
    call letter
    cmp eax, -1
    je strand_done
    imul eax, eax, 255         ; scale the value to 0-255
    mov rcx, [levels]
    dec rcx
    xor edx, edx
    div ecx
    mov r12d, eax
    call letter
    imul r10d, eax, 52
    call letter
    add r10d, eax
fill:
    cmp r13, [pixels]
    jae run
    test r10d, r10d
    jle run
    lea rax, [r14 + r13]
    mov [planes + rax], r12b
    inc r13
    dec r10d
    jmp fill
strand_done:
    inc r15
    cmp r15, 3
    jl strand

    ; how much must the picture shrink to fit the terminal?
    mov r12d, 1
    mov eax, 16                ; ioctl: ask for the terminal size
    mov edi, 1
    mov esi, 0x5413
    mov rdx, winsize
    syscall
    test rax, rax
    jnz sized                  ; not a terminal: keep full size
    movzx ecx, word [winsize]      ; rows
    movzx ebx, word [winsize + 2]  ; columns
    test ecx, ecx
    jz sized
    test ebx, ebx
    jz sized
    add ecx, ecx               ; two pixels per row
fit:
    mov rax, r12
    imul rax, rbx
    cmp rax, [width]
    jl bigger
    mov rax, r12
    imul rax, rcx
    cmp rax, [height]
    jge sized
bigger:
    inc r12
    jmp fit
sized:
    cmp r12, [step]
    je draw
    mov [step], r12
    mov rsi, clear             ; size changed: clear the screen
    mov edx, 4
    call print
draw:
    ; each character shows two pixels, one above the other
    mov rdi, out
    mov eax, 0x00485B1B        ; ESC [ H
    stosd
    dec rdi
    xor r12d, r12d             ; y
line:
    xor r13d, r13d             ; x
cell:
    mov rsi, r12
    imul rsi, [width]
    add rsi, r13
    mov eax, 0x38335B1B        ; ESC [ 3 8
    stosd
    mov eax, 0x003B323B        ; ;2;
    stosd
    dec rdi
    call colour                ; top pixel = text colour
    mov eax, 0x323B3834        ; 48;2
    stosd
    mov al, ';'
    stosb
    mov rax, r12
    add rax, [step]
    cmp rax, [height]
    jge .same                  ; no row below: repeat this one
    mov rax, [step]
    imul rax, [width]
    add rsi, rax
.same:
    call colour                ; bottom pixel = background
    mov byte [rdi - 1], 'm'
    mov eax, 0x008096E2        ; upper half block
    stosd
    dec rdi
    add r13, [step]
    cmp r13, [width]
    jl cell
    mov eax, [reset]
    stosd
    add r12, [step]
    add r12, [step]
    cmp r12, [height]
    jge shown                  ; no new line after the last row, so no scrolling
    mov al, 10
    stosb
    jmp line
shown:

    mov rsi, out
    mov rdx, rdi
    sub rdx, rsi
    call print
    mov eax, 35                ; wait before the next frame
    mov rdi, delay
    xor esi, esi
    syscall
    jmp frame

quit:
    mov eax, 60
    xor edi, edi
    syscall

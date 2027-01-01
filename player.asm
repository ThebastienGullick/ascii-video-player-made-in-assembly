
%define MAXPIX (320 * 240)

section .data
clear:   db 27, "[2J"
reset:   db 27, "[0m", 10

section .bss
inbuf:   resb 65536
inpos:   resq 1
inlen:   resq 1
gtab:    resb 512              
ltab:    resb 512              
gstack:  resb 256
lstack:  resb 256
gsp:     resq 1
lsp:     resq 1
width:   resq 1
height:  resq 1
fps:     resq 1               
levels:  resq 1
pixels:  resq 1           
delay:   resq 2
step:    resq 1        
winsize: resw 4               
planes:  resb MAXPIX * 3       
out:     resb MAXPIX * 24 + 4096

section .text
global _start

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
    cmp edx, 13                
    je raw
    mov eax, edx
    ret
.end:
    mov eax, -1
    ret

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


number:
    xor r8d, r8d
    mov r9d, 1000
    xor r10d, r10d         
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

colour:
    movzx eax, byte [planes + rsi]
    call decimal
    movzx eax, byte [planes + MAXPIX + rsi]
    call decimal
    movzx eax, byte [planes + MAXPIX * 2 + rsi]
    jmp decimal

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

rules:                      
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
    xor r15d, r15d           
strand:
    call gchar
    cmp eax, -1
    je quit
local:                      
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
    imul r14, r15, MAXPIX    
    xor r13d, r13d            
run:
    call letter
    cmp eax, -1
    je strand_done
    imul eax, eax, 255     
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

    mov r12d, 1
    mov eax, 16               
    mov edi, 1
    mov esi, 0x5413
    mov rdx, winsize
    syscall
    test rax, rax
    jnz sized                  
    movzx ecx, word [winsize]     
    movzx ebx, word [winsize + 2] 
    test ecx, ecx
    jz sized
    test ebx, ebx
    jz sized
    add ecx, ecx              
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
    mov rsi, clear           
    mov edx, 4
    call print
draw:
   
    mov rdi, out
    mov eax, 0x00485B1B        
    stosd
    dec rdi
    xor r12d, r12d            
line:
    xor r13d, r13d          
cell:
    mov rsi, r12
    imul rsi, [width]
    add rsi, r13
    mov eax, 0x38335B1B      
    stosd
    mov eax, 0x003B323B       
    stosd
    dec rdi
    call colour               
    mov eax, 0x323B3834       
    stosd
    mov al, ';'
    stosb
    mov rax, r12
    add rax, [step]
    cmp rax, [height]
    jge .same                
    mov rax, [step]
    imul rax, [width]
    add rsi, rax
.same:
    call colour               
    mov byte [rdi - 1], 'm'
    mov eax, 0x008096E2        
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
    jge shown                 
    mov al, 10
    stosb
    jmp line
shown:

    mov rsi, out
    mov rdx, rdi
    sub rdx, rsi
    call print
    mov eax, 35               
    mov rdi, delay
    xor esi, esi
    syscall
    jmp frame

quit:
    mov eax, 60
    xor edi, edi
    syscall

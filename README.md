# ascii-video-player-made-in-assembly
 Plays movie.txt  in the terminal. 
 should work on linux and windows
if you want to change the movie change movie.txt its preset to bee movie obviously
<hr>
<h2>To run in terminal code space run these commands:</h2>
sudo apt update && sudo apt install -y nasm
nasm -felf64 player.asm -o player.o
ld player.o -o player
./player < movie.txt

<h2>Full bee movie</h2>
sudo apt update && sudo apt install -y nasm
nasm -felf64 player.asm -o player.o
ld player.o -o player
./player < film.txt.txt

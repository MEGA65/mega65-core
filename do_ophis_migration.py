import subprocess

txt = '''./src/i2ctest.a65
./src/bitmap800x480.a65
./src/megacartstub.a65
./src/utilities/hdmitest.a65
./src/utilities/mega65_keyboardtest.a65
./src/utilities/tftpserver.a65
./src/utilities/vfpgatest.a65
./src/utilities/ethertxtest.a65
./src/utilities/hdmistatus.a65
./src/utilities/scope.a65
./src/utilities/c65test02prg.a65
./src/utilities/sdbitbash.a65
./src/utilities/c65-rom-910111-fastload-patch.a65
./src/utilities/vertical_rasters_test.a65
./src/utilities/test01prg.a65
./src/tests/packedtileset.a65
./src/tests/thumbnail.a65
./src/tests/bitplanes.a65
./src/tests/test_fdc_equal_flag.a65
./src/tests/text_overwrite.a65
./src/tests/keyboard.a65
./src/tests/fatload.a65'''

# ./src/utilities/diskmenu.a65
# ./src/tests/test_diskmenu_sort.a65
# ./src/utilities/diskmenuc000.a65
# ./src/utilities/diskmenuprg.a65

infiles = txt.split('\n')
for infile in infiles:
    outfile = infile[:-4]+'.asm'
    binfile = infile[:-4]+'.bin'
    prgfile = infile[:-4]+'.prg'
    #print(outfile)
    #subprocess.run(['python3', 'ophis_to_acme.py', infile, outfile], check=True)
    #print(prgfile)
    #subprocess.run(['make', prgfile], check=True)
    #subprocess.run(['make', binfile], check=True)
    print(f'* Ophis source: {infile} Ophis binary: {binfile} Acme source: {outfile} Acme binary: {prgfile}')
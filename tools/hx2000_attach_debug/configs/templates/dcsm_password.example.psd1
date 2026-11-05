# Copy to configs/user/<board>_password.psd1. Never commit actual passwords.
# Replace each placeholder with exactly 8 hexadecimal digits in quotes, no 0x.
# Order: CSMKEY0, CSMKEY1, CSMKEY2, CSMKEY3 (not a byte-reversed string).
# Remove a zone ONLY if it is already open. Both protected zones require keys.
@{
    SchemaVersion = 1
    Zone1 = @('KEY0_HERE', 'KEY1_HERE', 'KEY2_HERE', 'KEY3_HERE')
    Zone2 = @('KEY0_HERE', 'KEY1_HERE', 'KEY2_HERE', 'KEY3_HERE')
}

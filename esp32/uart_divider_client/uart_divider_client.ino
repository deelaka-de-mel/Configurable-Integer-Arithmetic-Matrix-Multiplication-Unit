#include <Arduino.h>
#include <ctype.h>
#include <string.h>

constexpr int FPGA_RX_PIN = 16;  // Connect to FPGA uart_tx.
constexpr int FPGA_TX_PIN = 17;  // Connect to FPGA uart_rx.
constexpr unsigned long FPGA_BAUD = 9600;
constexpr unsigned long RESPONSE_TIMEOUT_MS = 1000;
constexpr size_t MAX_OPERAND_BYTES = 16;
constexpr size_t MAX_RESPONSE_BYTES = 2 * MAX_OPERAND_BYTES;
constexpr uint8_t REQUEST_SYNC = 0xA5;
constexpr uint8_t OP_DIVIDE = 0x02;

HardwareSerial fpgaUart(1);

enum class InputStep { Width, Dividend, Divisor };
InputStep inputStep = InputStep::Width;
uint8_t width = 0;
uint8_t dividend[MAX_OPERAND_BYTES];
uint8_t divisor[MAX_OPERAND_BYTES];
char inputLine[96];
size_t inputLength = 0;
bool lineTooLong = false;

static void printPrompt() {
    switch (inputStep) {
        case InputStep::Width:    Serial.print("Width (8, 16, 32, 64, or 128): "); break;
        case InputStep::Dividend: Serial.print("Dividend (decimal or 0x hex): "); break;
        case InputStep::Divisor:  Serial.print("Divisor (decimal or 0x hex): "); break;
    }
}

static uint8_t parseWidth(const char* text) {
    if (strcmp(text, "8") == 0) return 8;
    if (strcmp(text, "16") == 0) return 16;
    if (strcmp(text, "32") == 0) return 32;
    if (strcmp(text, "64") == 0) return 64;
    if (strcmp(text, "128") == 0) return 128;
    return 0;
}

static int digitValue(char ch) {
    if (ch >= '0' && ch <= '9') return ch - '0';
    if (ch >= 'a' && ch <= 'f') return 10 + ch - 'a';
    if (ch >= 'A' && ch <= 'F') return 10 + ch - 'A';
    return -1;
}

static bool parseOperand(const char* text, uint8_t* bytes, size_t byteCount) {
    unsigned base = 10;
    if (text[0] == '0' && (text[1] == 'x' || text[1] == 'X')) {
        text += 2;
        base = 16;
    }
    if (*text == '\0') return false;

    memset(bytes, 0, byteCount);
    for (; *text != '\0'; ++text) {
        const int digit = digitValue(*text);
        if (digit < 0 || static_cast<unsigned>(digit) >= base) return false;

        // Multiply the little-endian value by the input base, then add the digit.
        unsigned carry = static_cast<unsigned>(digit);
        for (size_t i = 0; i < byteCount; ++i) {
            const unsigned value = bytes[i] * base + carry;
            bytes[i] = static_cast<uint8_t>(value);
            carry = value >> 8;
        }
        if (carry != 0) return false;
    }
    return true;
}

static void printDecimal(const uint8_t* bytes, size_t byteCount) {
    uint8_t quotient[MAX_OPERAND_BYTES];
    memcpy(quotient, bytes, byteCount);
    char digits[39];  // A 128-bit unsigned integer needs at most 39 digits.
    size_t digitCount = 0;

    do {
        // Divide the full value by ten. Each remainder supplies one decimal digit.
        unsigned remainder = 0;
        for (size_t i = byteCount; i > 0; --i) {
            const unsigned value = (remainder << 8) | quotient[i - 1];
            quotient[i - 1] = static_cast<uint8_t>(value / 10);
            remainder = value % 10;
        }
        digits[digitCount++] = static_cast<char>('0' + remainder);
        while (byteCount > 0 && quotient[byteCount - 1] == 0) --byteCount;
    } while (byteCount > 0);

    while (digitCount > 0) Serial.write(digits[--digitCount]);
}

static void printHex(const uint8_t* bytes, size_t byteCount) {
    const char hexDigits[] = "0123456789ABCDEF";
    Serial.print("0x");
    for (size_t i = byteCount; i > 0; --i) {
        const uint8_t value = bytes[i - 1];
        Serial.write(hexDigits[value >> 4]);
        Serial.write(hexDigits[value & 0x0F]);
    }
}

static void printResult(const char* label, const uint8_t* bytes, size_t byteCount) {
    Serial.print(label);
    Serial.print(": ");
    printDecimal(bytes, byteCount);
    Serial.print(" (");
    printHex(bytes, byteCount);
    Serial.println(")");
}

static void divideOnFpga() {
    const size_t operandBytes = width / 8;
    const size_t responseBytes = 2 * operandBytes;
    uint8_t packet[3 + 2 * MAX_OPERAND_BYTES] = {REQUEST_SYNC, OP_DIVIDE, width};
    memcpy(packet + 3, dividend, operandBytes);
    memcpy(packet + 3 + operandBytes, divisor, operandBytes);

    while (fpgaUart.available() > 0) fpgaUart.read();
    const size_t packetBytes = 3 + 2 * operandBytes;
    if (fpgaUart.write(packet, packetBytes) != packetBytes) {
        Serial.println("Could not send the full request.");
        return;
    }

    uint8_t response[MAX_RESPONSE_BYTES];
    size_t received = 0;
    fpgaUart.flush(true);  // Wait for TX idle without discarding received bytes.
    const unsigned long txDoneUs = micros();
    unsigned long firstByteUs = 0;
    while (received < responseBytes && micros() - txDoneUs < RESPONSE_TIMEOUT_MS * 1000UL) {
        if (fpgaUart.available() == 0) {
            // Avoid a millisecond polling delay while timing the first byte.
            if (received != 0) delay(1);
            continue;
        }
        if (received == 0) firstByteUs = micros() - txDoneUs;
        const int nextByte = fpgaUart.read();
        if (nextByte >= 0) response[received++] = static_cast<uint8_t>(nextByte);
    }
    if (received != responseBytes) {
        Serial.printf("FPGA response timed out (%u/%u bytes received).\n",
                      static_cast<unsigned>(received), static_cast<unsigned>(responseBytes));
        return;
    }

    uint8_t divisorBits = 0;
    for (size_t i = 0; i < operandBytes; ++i) divisorBits |= divisor[i];
    if (divisorBits == 0) {
        Serial.println("Division by zero. Displaying the FPGA's all-ones quotient and original dividend.");
    }
    printResult("Quotient", response, operandBytes);
    printResult("Remainder", response + operandBytes, operandBytes);
    Serial.printf("Time to first response byte: %lu us\r\n", firstByteUs);
}

static void handleInput(const char* text) {
    if (inputStep == InputStep::Width) {
        width = parseWidth(text);
        if (width != 0) inputStep = InputStep::Dividend;
        else Serial.println("Choose 8, 16, 32, 64, or 128 bits.");
    } else {
        uint8_t* operand = (inputStep == InputStep::Dividend) ? dividend : divisor;
        if (!parseOperand(text, operand, width / 8)) {
            Serial.printf("Enter an unsigned value that fits in %u bits.\n",
                          static_cast<unsigned>(width));
        } else if (inputStep == InputStep::Dividend) {
            inputStep = InputStep::Divisor;
        } else {
            divideOnFpga();
            inputStep = InputStep::Width;
        }
    }
}

void setup() {
    Serial.begin(115200);
    fpgaUart.begin(FPGA_BAUD, SERIAL_8N1, FPGA_RX_PIN, FPGA_TX_PIN);
    fpgaUart.setRxFIFOFull(1);  // Make the first byte available immediately.
    Serial.println("\nFPGA unsigned divider");
    printPrompt();
}

void loop() {
    while (Serial.available() > 0) {
        const char ch = static_cast<char>(Serial.read());
        if (ch == '\r') continue;
        if (ch != '\n') {
            if (inputLength < sizeof(inputLine) - 1) inputLine[inputLength++] = ch;
            else lineTooLong = true;
            continue;
        }

        if (lineTooLong) {
            Serial.println("Input line is too long.");
        } else {
            while (inputLength > 0 && isspace(static_cast<unsigned char>(inputLine[inputLength - 1]))) {
                --inputLength;
            }
            inputLine[inputLength] = '\0';
            const char* text = inputLine;
            while (isspace(static_cast<unsigned char>(*text))) ++text;
            Serial.println(text);
            handleInput(text);
        }
        inputLength = 0;
        lineTooLong = false;
        printPrompt();
    }
}

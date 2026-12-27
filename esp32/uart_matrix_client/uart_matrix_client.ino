#include <Arduino.h>
#include <ctype.h>
#include <stdlib.h>

constexpr int FPGA_RX_PIN = 16;  // Connect to FPGA uart_tx.
constexpr int FPGA_TX_PIN = 17;  // Connect to FPGA uart_rx.
constexpr unsigned long FPGA_BAUD = 9600;
constexpr unsigned long RESPONSE_TIMEOUT_MS = 1000;
constexpr size_t MAX_ENTRIES = 49;
constexpr size_t RESULT_ENTRY_BYTES = 3;
constexpr uint8_t REQUEST_SYNC = 0xA5;
constexpr uint8_t OP_MATRIX_MULTIPLY = 0x03;

HardwareSerial fpgaUart(1);

static bool readLine(char* line, size_t capacity) {
    size_t length = 0;
    bool tooLong = false;
    for (;;) {
        const int ch = Serial.read();
        if (ch < 0) {
            delay(1);
        } else if (ch == '\n') {
            line[length] = '\0';
            if (tooLong) Serial.println("Input line is too long.");
            else Serial.println(line);
            return !tooLong;
        } else if (ch != '\r') {
            if (length < capacity - 1) line[length++] = static_cast<char>(ch);
            else tooLong = true;
        }
    }
}

static const char* skipSpaces(const char* text) {
    while (isspace(static_cast<unsigned char>(*text))) ++text;
    return text;
}

static uint8_t readDimension() {
    char line[32];
    for (;;) {
        Serial.print("Square matrix dimension (3, 5, or 7): ");
        if (!readLine(line, sizeof(line))) continue;

        char* end;
        const long value = strtol(line, &end, 10);
        if (*skipSpaces(end) == '\0' && (value == 3 || value == 5 || value == 7)) {
            return static_cast<uint8_t>(value);
        }
        Serial.println("Choose 3, 5, or 7.");
    }
}

static bool parseRow(const char* text, uint8_t* entries, size_t dimension) {
    for (size_t col = 0; col < dimension; ++col) {
        text = skipSpaces(text);
        char* end;
        const long value = strtol(text, &end, 10);
        if (end == text || value < -128 || value > 127) return false;
        if (*end != '\0' && !isspace(static_cast<unsigned char>(*end))) return false;
        entries[col] = static_cast<uint8_t>(value);
        text = end;
    }
    return *skipSpaces(text) == '\0';
}

static void readMatrix(char name, uint8_t* entries, size_t dimension) {
    char line[80];
    for (size_t row = 0; row < dimension;) {
        Serial.printf("Matrix %c row %u (%u space-separated values): ",
                      name, static_cast<unsigned>(row + 1), static_cast<unsigned>(dimension));
        if (!readLine(line, sizeof(line))) continue;
        if (parseRow(line, entries + row * dimension, dimension)) ++row;
        else Serial.println("Enter exactly the requested number of values from -128 to 127.");
    }
}

static void exchangeMatrices(const uint8_t* request, uint8_t dimension) {
    const size_t entryCount = static_cast<size_t>(dimension) * dimension;
    const size_t requestBytes = 3 + 2 * entryCount;
    const size_t responseBytes = RESULT_ENTRY_BYTES * entryCount;

    while (fpgaUart.available() > 0) fpgaUart.read();
    if (fpgaUart.write(request, requestBytes) != requestBytes) {
        Serial.println("Could not send the full matrix request.");
        return;
    }

    uint8_t response[RESULT_ENTRY_BYTES * MAX_ENTRIES];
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
        const int ch = fpgaUart.read();
        if (ch >= 0) response[received++] = static_cast<uint8_t>(ch);
    }
    if (received != responseBytes) {
        Serial.printf("FPGA response timed out (%u/%u bytes received).\n",
                      static_cast<unsigned>(received), static_cast<unsigned>(responseBytes));
        return;
    }

    Serial.println("Result A x B:");
    for (size_t i = 0; i < entryCount; ++i) {
        const uint8_t* bytes = response + RESULT_ENTRY_BYTES * i;
        int32_t value = int32_t(bytes[0]) | (int32_t(bytes[1]) << 8) | (int32_t(bytes[2]) << 16);
        if (value & 0x800000) value -= 0x1000000;
        Serial.print(value);
        if ((i + 1) % dimension == 0) Serial.println();
        else Serial.print(' ');
    }
    Serial.printf("Time to first response byte: %lu us\r\n", firstByteUs);
}

void setup() {
    Serial.begin(115200);
    fpgaUart.begin(FPGA_BAUD, SERIAL_8N1, FPGA_RX_PIN, FPGA_TX_PIN);
    fpgaUart.setRxFIFOFull(1);  // Make the first byte available immediately.
    Serial.println("\nFPGA signed 8-bit matrix multiplication");
}

void loop() {
    const uint8_t dimension = readDimension();
    const size_t entryCount = static_cast<size_t>(dimension) * dimension;
    uint8_t request[3 + 2 * MAX_ENTRIES] = {REQUEST_SYNC, OP_MATRIX_MULTIPLY, dimension};
    readMatrix('A', request + 3, dimension);
    readMatrix('B', request + 3 + entryCount, dimension);
    exchangeMatrices(request, dimension);
}

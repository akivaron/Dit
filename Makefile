SDK := $(shell xcrun -sdk macosx --show-sdk-path)
AS := as
LD := ld
ASFLAGS := -arch arm64
LDFLAGS := -arch arm64 -lSystem -syslibroot $(SDK) -e _main

BUILD_DIR := build
TARGET := $(BUILD_DIR)/dit
SRC := src/dit.s
OBJ := $(BUILD_DIR)/dit.o

.PHONY: all clean run run-file test watch

all: $(TARGET)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(OBJ): $(SRC) | $(BUILD_DIR)
	$(AS) $(ASFLAGS) -o $@ $<

$(TARGET): $(OBJ)
	$(LD) $(LDFLAGS) -o $@ $<

run: $(TARGET)
	./$(TARGET)

run-file: $(TARGET)
	sh tools/dit-run.sh $(FILE)

test: $(TARGET)
	sh tests/run_tests.sh

watch: $(TARGET)
	sh tools/dit-watch.sh $(FILE)

clean:
	rm -rf $(BUILD_DIR)

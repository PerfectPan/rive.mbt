// Standalone test oracle. Link only against the pinned Rive unit-test build.
#include "rive/artboard.hpp"
#include "rive/file.hpp"
#include "utils/no_op_factory.hpp"
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

// Lengths and delimiters in the test protocol must survive names containing
// tabs, line breaks or Unicode. Dimensions round trip as IEEE-754 float32.
static void writeName(std::ostream& out, const std::string& name) {
  out << ',' << std::hex << std::setfill('0');
  for (unsigned char c : name) out << std::setw(2) << unsigned(c);
  out << std::dec;
}

int main(int argc, char** argv) {
  if (argc != 3) return 2;
  rive::NoOpFactory factory;
  std::ofstream out(argv[2], std::ios::binary);
  out << std::setprecision(9);
  std::string file;
  while (std::getline(std::cin, file)) {
    std::ifstream input(std::string(argv[1]) + "/" + file, std::ios::binary);
    if (!input) return 3;
    std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(input)), {});
    rive::ImportResult result = rive::ImportResult::malformed;
    auto doc = rive::File::import(bytes, &factory, &result, nullptr);
    if (result == rive::ImportResult::malformed && !doc) {
      out << "malformed\n";
      continue;
    }
    if (!doc || result != rive::ImportResult::success) return 4;
    out << doc->artboardCount();
    for (size_t i = 0; i < doc->artboardCount(); ++i) {
      auto* board = doc->artboard(i);
      if (!board) return 5;
      out << '\t' << board->width() << ',' << board->height() << ','
          << board->animationCount() << ',' << board->stateMachineCount();
      writeName(out, board->name());
      for (size_t j = 0; j < board->animationCount(); ++j) {
        writeName(out, board->animationNameAt(j));
      }
      for (size_t j = 0; j < board->stateMachineCount(); ++j) {
        writeName(out, board->stateMachineNameAt(j));
      }
    }
    out << '\n';
  }
  return out.flush() ? 0 : 6;
}

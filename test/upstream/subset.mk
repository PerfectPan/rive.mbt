# Link the pinned runtime's unit tests from every translation unit that lives
# in the public repository. Upstream's premake configuration also lists
# texture_compressor/src/write_ktx2.cpp, which belongs to a private sibling
# repository, so its default target cannot be built from a public checkout.
#
# This file is not part of upstream and nothing in it edits upstream sources.
# Pass it after unit_tests.make so OBJECTS is already complete:
#   make -C out/debug -f unit_tests.make -f subset.mk -j8 subset
# tools/check-upstream-cpp.mjs keeps this list and cpp-test-expectations.json
# in step.
SKIP := $(OBJDIR)/write_ktx2.o $(OBJDIR)/texture_compressor_test.o $(OBJDIR)/fence_wait_thread_test.o
KEPT := $(filter-out $(SKIP),$(OBJECTS))

.PHONY: subset
subset: $(KEPT) $(LDDEPS)
	$(CXX) -o unit_tests_subset $(KEPT) $(RESOURCES) $(ALL_LDFLAGS) $(LIBS)

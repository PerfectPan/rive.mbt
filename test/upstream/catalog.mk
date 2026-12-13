# Reuse the upstream test build's compiler flags, feature defines and libraries.
# The optional target does not modify upstream sources or the unit test binary.
include unit_tests.make

.PHONY: catalog
catalog: $(OBJDIR)/no_op_factory.o $(LDDEPS)
	$(CXX) $(ALL_CXXFLAGS) $(ALL_LDFLAGS) -MF "$(OUTPUT).d" -o "$(OUTPUT)" "$(SOURCE)" "$(OBJDIR)/no_op_factory.o" $(LIBS)

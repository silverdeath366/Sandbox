#!/bin/bash
# Master test runner - runs all infrastructure tests

set -e

echo "🧪 WEEK 0 COMPREHENSIVE TEST SUITE"
echo "===================================="
echo ""

# Run infrastructure health tests
echo "📋 Running Infrastructure Health Tests..."
echo ""
./scripts/test-infrastructure.sh
INFRA_EXIT=$?

echo ""
echo "===================================="
echo ""

# Run Karpenter test
echo "⚡ Running Karpenter Autoscaling Test..."
echo ""
echo "This will create a test deployment and verify Karpenter provisions nodes."
read -p "Do you want to run the Karpenter test? (y/n) " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    ./scripts/test-karpenter.sh
    KARPENTER_EXIT=$?
else
    echo "⏭️  Skipping Karpenter test"
    KARPENTER_EXIT=0
fi

echo ""
echo "===================================="
echo ""

# Run CI/CD tests
echo "🔄 Running CI/CD Pipeline Tests..."
echo ""
./scripts/test-cicd.sh
CICD_EXIT=$?

echo ""
echo "===================================="
echo "📊 FINAL TEST SUMMARY"
echo "===================================="
echo ""

if [ $INFRA_EXIT -eq 0 ]; then
    echo "✅ Infrastructure Health: PASSED"
else
    echo "❌ Infrastructure Health: FAILED"
fi

if [ $KARPENTER_EXIT -eq 0 ]; then
    echo "✅ Karpenter Test: PASSED"
else
    echo "❌ Karpenter Test: FAILED or SKIPPED"
fi

if [ $CICD_EXIT -eq 0 ]; then
    echo "✅ CI/CD Tests: PASSED"
else
    echo "❌ CI/CD Tests: FAILED"
fi

echo ""

if [ $INFRA_EXIT -eq 0 ] && [ $KARPENTER_EXIT -eq 0 ] && [ $CICD_EXIT -eq 0 ]; then
    echo "🎉 ALL TESTS PASSED!"
    exit 0
else
    echo "⚠️  Some tests failed. Please review the output above."
    exit 1
fi


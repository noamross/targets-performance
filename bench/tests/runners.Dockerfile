# For test_sbatch_count.sh and test_host.sh. Build it from the repository root:
#   docker build -t runners-test - < bench/tests/runners.Dockerfile
FROM ubuntu:24.04
RUN apt-get -qq update && apt-get -qq install -y jq procps >/dev/null

# For test_sbatch_count.sh and test_host.sh. Build it from the repository root:
#   docker build -t gha-parallel-test - < gha-parallel/tests/Dockerfile
FROM ubuntu:24.04
RUN apt-get -qq update && apt-get -qq install -y jq procps >/dev/null

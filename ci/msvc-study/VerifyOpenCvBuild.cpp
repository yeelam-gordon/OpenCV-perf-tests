#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <vector>

static void require(bool condition, const char* message)
{
    if (!condition)
        throw std::runtime_error(message);
}

int main()
{
    try {
        cv::Mat a = (cv::Mat_<double>(2, 2) << 1, 2, 3, 4);
        cv::Mat product = a * a;
        cv::Mat expected = (cv::Mat_<double>(2, 2) << 7, 10, 15, 22);
        require(cv::norm(product, expected, cv::NORM_INF) < 1e-12, "matrix product");

        cv::Mat image(64, 64, CV_8UC3);
        for (int y = 0; y < image.rows; ++y)
            for (int x = 0; x < image.cols; ++x)
                image.at<cv::Vec3b>(y, x) = cv::Vec3b(x * 3, y * 3, (x + y) * 2);
        std::vector<unsigned char> png;
        require(cv::imencode(".png", image, png), "PNG encode");
        cv::Mat decoded = cv::imdecode(png, cv::IMREAD_COLOR);
        require(!decoded.empty() && cv::norm(image, decoded, cv::NORM_INF) == 0, "PNG roundtrip");

        cv::Mat constant(64, 64, CV_8U, cv::Scalar(73)), blurred;
        cv::GaussianBlur(constant, blurred, cv::Size(7, 7), 1.5);
        require(cv::norm(constant, blurred, cv::NORM_INF) == 0, "constant Gaussian blur");

        cv::Mat impulse = cv::Mat::zeros(16, 16, CV_64F), spectrum, restored;
        impulse.at<double>(0, 0) = 1;
        cv::dft(impulse, spectrum, cv::DFT_COMPLEX_OUTPUT);
        cv::dft(spectrum, restored, cv::DFT_INVERSE | cv::DFT_REAL_OUTPUT | cv::DFT_SCALE);
        require(cv::norm(impulse, restored, cv::NORM_INF) < 1e-12, "DFT roundtrip");

        cv::Mat diagonal = cv::Mat::zeros(3, 3, CV_64F), singular;
        diagonal.at<double>(0, 0) = 3;
        diagonal.at<double>(1, 1) = 2;
        diagonal.at<double>(2, 2) = 1;
        cv::SVD::compute(diagonal, singular);
        for (int i = 0; i < 3; ++i)
            require(std::abs(singular.at<double>(i) - (3 - i)) < 1e-12, "SVD");
        std::cout << "PASSED 5 native checks; OpenCV " << CV_VERSION << '\n';
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "FAILED native verification: " << error.what() << '\n';
        return 1;
    }
}
